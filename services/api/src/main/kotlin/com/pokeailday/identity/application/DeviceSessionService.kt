package com.pokeailday.identity.application

import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.api.response.DeviceInfoResponse
import com.pokeailday.identity.api.response.DeviceSessionResponse
import com.pokeailday.identity.application.port.IdentityRepository
import com.pokeailday.identity.application.port.PendingLogin
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import org.springframework.web.server.ResponseStatusException
import java.security.SecureRandom
import java.time.Instant
import java.util.Base64
import java.util.UUID

@Service
class DeviceSessionService(
    private val repository: IdentityRepository,
) {
    @Transactional
    fun exchange(
        code: String,
        deviceId: UUID? = null,
    ): DeviceSessionResponse {
        val login =
            repository.consumeLoginCode(TokenHash.sha256(code))
                ?: throw ResponseStatusException(HttpStatus.UNAUTHORIZED, "Login code is invalid or expired")
        // A web login must be completed in the tab that initiated this attempt.
        // The prefix is part of the stored code hash and cannot be removed to fall back to native login.
        if (code.startsWith("web.") != (deviceId != null) || (deviceId != null && login.second != deviceId)) {
            throw ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid login binding")
        }
        return createSession(login.first, login.second, login.third, web = deviceId != null)
    }

    @Transactional
    fun issueVerified(pending: PendingLogin): DeviceSessionResponse {
        val flow = pending.flow
        val user =
            repository.resolveIdentity(
                flow.provider,
                pending.subject,
                pending.githubLogin,
                flow.attempt?.linkSessionId,
                pending.existingOwner,
            )
        // Linking replaces this Mac's credential. A later logout must not leave the old session usable.
        flow.attempt?.linkSessionId?.let(repository::revokeSession)
        return createSession(user, flow.deviceId, flow.deviceName, web = flow.attempt == null)
    }

    @Transactional
    fun refresh(
        token: String,
        principal: AuthenticatedDevice,
    ): DeviceSessionResponse {
        // Deletion locks the account before touching sessions.
        if (!repository.lockExistingAccount(principal.userId)) {
            throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
        }
        if (!repository.revokeToken(principal.sessionId, TokenHash.sha256(token))) {
            throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
        }
        return createSession(principal.userId, principal.deviceId, repository.deviceName(principal.sessionId))
    }

    fun sessions(principal: AuthenticatedDevice): List<DeviceInfoResponse> = repository.sessions(principal.userId)

    fun revoke(principal: AuthenticatedDevice) = repository.revokeSession(principal.sessionId)

    @Transactional
    fun revokeDevice(
        principal: AuthenticatedDevice,
        deviceId: UUID,
    ) {
        if (!repository.lockExistingAccount(principal.userId)) {
            throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
        }
        if (repository.revokeDevice(principal.userId, deviceId) == 0) {
            throw ResponseStatusException(HttpStatus.NOT_FOUND, "No active session exists for this device")
        }
    }

    fun authenticate(token: String): AuthenticatedDevice? {
        val principal = repository.authenticate(TokenHash.sha256(token)) ?: return null
        repository.touch(principal.sessionId)
        return principal
    }

    private fun createSession(
        userId: UUID,
        deviceId: UUID,
        deviceName: String,
        web: Boolean = false,
    ): DeviceSessionResponse {
        val secret = Base64.getUrlEncoder().withoutPadding().encodeToString(ByteArray(32).also(SecureRandom()::nextBytes))
        val token = if (web) "web.$secret" else secret
        val expires = Instant.now().plusSeconds(if (web) 3600L else 60L * 60 * 24 * 30)
        repository.insertSession(userId, deviceId, deviceName.take(120), TokenHash.sha256(token), expires)
        return DeviceSessionResponse(token, expires, userId)
    }
}
