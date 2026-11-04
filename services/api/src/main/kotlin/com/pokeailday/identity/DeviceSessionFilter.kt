package com.pokeailday.identity

import jakarta.servlet.FilterChain
import jakarta.servlet.http.HttpServletRequest
import jakarta.servlet.http.HttpServletResponse
import org.springframework.jdbc.core.JdbcTemplate
import org.springframework.stereotype.Component
import org.springframework.web.filter.OncePerRequestFilter
import java.security.MessageDigest
import java.util.UUID

data class AuthenticatedDevice(val userId: UUID, val sessionId: UUID, val deviceId: UUID)

@Component
class DeviceSessionFilter(private val jdbc: JdbcTemplate) : OncePerRequestFilter() {
    override fun doFilterInternal(request: HttpServletRequest, response: HttpServletResponse, chain: FilterChain) {
        val token = request.getHeader("Authorization")?.takeIf { it.startsWith("Bearer ") }?.substring(7)
        if (!token.isNullOrBlank()) {
            val hash = sha256(token)
            val principal = jdbc.query(
                """SELECT id, user_id, device_id FROM device_sessions
                   WHERE token_hash = ? AND revoked_at IS NULL AND expires_at > CURRENT_TIMESTAMP""".trimIndent(),
                { rs, _ -> AuthenticatedDevice(rs.getObject("user_id", UUID::class.java), rs.getObject("id", UUID::class.java), rs.getObject("device_id", UUID::class.java)) },
                hash,
            ).firstOrNull()
            if (principal != null) {
                request.setAttribute(PRINCIPAL_ATTRIBUTE, principal)
                jdbc.update("UPDATE device_sessions SET last_seen_at = CURRENT_TIMESTAMP WHERE id = ?", principal.sessionId)
            }
            if (principal == null && request.requestURI.startsWith("/v1/") &&
                request.requestURI !in PUBLIC_PATHS
            ) {
                response.sendError(HttpServletResponse.SC_UNAUTHORIZED)
                return
            }
        } else if (request.requestURI.startsWith("/v1/") && request.requestURI !in PUBLIC_PATHS) {
            response.sendError(HttpServletResponse.SC_UNAUTHORIZED)
            return
        }
        chain.doFilter(request, response)
    }

    companion object {
        const val PRINCIPAL_ATTRIBUTE = "pokeailday.authenticatedDevice"
        private val PUBLIC_PATHS = setOf("/v1/status", "/v1/game-policy", "/v1/store/catalog", "/v1/auth/github/start", "/v1/auth/github/callback", "/v1/auth/session/exchange")
        fun sha256(value: String): String = MessageDigest.getInstance("SHA-256")
            .digest(value.toByteArray()).joinToString("") { "%02x".format(it) }
    }
}
