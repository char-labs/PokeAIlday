package com.pokeailday.identity

import jakarta.servlet.http.HttpServletRequest
import org.springframework.http.HttpStatus
import org.springframework.http.ResponseEntity
import org.springframework.jdbc.core.JdbcTemplate
import org.springframework.transaction.annotation.Transactional
import org.springframework.web.bind.annotation.DeleteMapping
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestAttribute
import org.springframework.web.bind.annotation.RestController
import org.springframework.web.server.ResponseStatusException
import java.security.SecureRandom
import java.time.Instant
import java.util.Base64
import java.util.UUID

data class ExchangeRequest(val code: String)
data class DeviceSessionResponse(val token: String, val expiresAt: Instant, val userId: UUID)
data class DeviceInfoResponse(val deviceId: UUID, val deviceName: String, val createdAt: Instant, val lastSeenAt: Instant)

@RestController
@RequestMapping("/v1/auth")
class DeviceSessionController(private val jdbc: JdbcTemplate) {
    @PostMapping("/session/exchange")
    @Transactional
    fun exchange(@RequestBody body: ExchangeRequest): DeviceSessionResponse {
        val codeHash = DeviceSessionFilter.sha256(body.code)
        val login = jdbc.query(
            """UPDATE login_codes SET consumed_at = CURRENT_TIMESTAMP WHERE code_hash = ? AND consumed_at IS NULL
               AND expires_at > CURRENT_TIMESTAMP RETURNING user_id, device_id, device_name""".trimIndent(),
            { rs, _ -> Triple(rs.getObject("user_id", UUID::class.java), rs.getObject("device_id", UUID::class.java), rs.getString("device_name")) },
            codeHash,
        ).firstOrNull() ?: throw ResponseStatusException(HttpStatus.UNAUTHORIZED, "Login code is invalid or expired")
        return createSession(login.first, login.second, login.third)
    }

    @PostMapping("/session/refresh")
    @Transactional
    fun refresh(request: HttpServletRequest, @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice): DeviceSessionResponse {
        val authorization = request.getHeader("Authorization")?.removePrefix("Bearer ") ?: ""
        val changed = jdbc.update(
            "UPDATE device_sessions SET revoked_at = CURRENT_TIMESTAMP WHERE id = ? AND token_hash = ? AND revoked_at IS NULL",
            principal.sessionId, DeviceSessionFilter.sha256(authorization),
        )
        if (changed != 1) throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
        val device = jdbc.queryForMap("SELECT device_name FROM device_sessions WHERE id = ?", principal.sessionId)["device_name"] as String
        return createSession(principal.userId, principal.deviceId, device)
    }

    @GetMapping("/sessions")
    fun sessions(@RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice): List<DeviceInfoResponse> =
        jdbc.query(
            """SELECT DISTINCT ON (device_id) device_id, device_name, created_at, last_seen_at FROM device_sessions
               WHERE user_id = ? AND revoked_at IS NULL AND expires_at > CURRENT_TIMESTAMP
               ORDER BY device_id, last_seen_at DESC""".trimIndent(),
            { rs, _ -> DeviceInfoResponse(rs.getObject("device_id", UUID::class.java), rs.getString("device_name"), rs.getTimestamp("created_at").toInstant(), rs.getTimestamp("last_seen_at").toInstant()) },
            principal.userId,
        )

    @DeleteMapping("/sessions")
    fun revoke(@RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice): ResponseEntity<Void> {
        jdbc.update("UPDATE device_sessions SET revoked_at = CURRENT_TIMESTAMP WHERE id = ?", principal.sessionId)
        return ResponseEntity.noContent().build()
    }

    @DeleteMapping("/sessions/{deviceId}")
    fun revokeDevice(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @PathVariable deviceId: UUID,
    ): ResponseEntity<Void> {
        val changed = jdbc.update(
            "UPDATE device_sessions SET revoked_at = CURRENT_TIMESTAMP WHERE user_id = ? AND device_id = ? AND revoked_at IS NULL",
            principal.userId, deviceId,
        )
        if (changed == 0) throw ResponseStatusException(HttpStatus.NOT_FOUND, "No active session exists for this device")
        return ResponseEntity.noContent().build()
    }

    private fun createSession(userId: UUID, deviceId: UUID, deviceName: String): DeviceSessionResponse {
        val bytes = ByteArray(32).also(SecureRandom()::nextBytes)
        val token = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
        val expires = Instant.now().plusSeconds(60L * 60 * 24 * 30)
        jdbc.update(
            """INSERT INTO device_sessions(id, user_id, device_id, device_name, token_hash, expires_at)
               VALUES (?, ?, ?, ?, ?, ?)""".trimIndent(),
            UUID.randomUUID(), userId, deviceId, deviceName.take(120), DeviceSessionFilter.sha256(token), expires,
        )
        return DeviceSessionResponse(token, expires, userId)
    }
}
