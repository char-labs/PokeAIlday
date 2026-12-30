package com.pokeailday.identity.application

import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.api.response.DeviceInfoResponse
import com.pokeailday.identity.api.response.DeviceSessionResponse
import com.pokeailday.identity.application.port.IdentityRepository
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
    fun exchange(code: String): DeviceSessionResponse {
        val login =
            repository.consumeLoginCode(TokenHash.sha256(code))
                ?: throw ResponseStatusException(HttpStatus.UNAUTHORIZED, "Login code is invalid or expired")
        return createSession(login.userId, login.deviceId, login.deviceName, login.provider, Instant.now())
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
        return createSession(principal.userId, principal.deviceId, repository.deviceName(principal.sessionId), principal.loginProvider)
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
        provider: String?,
        verifiedAt: Instant? = null,
    ): DeviceSessionResponse {
        val token = Base64.getUrlEncoder().withoutPadding().encodeToString(ByteArray(32).also(SecureRandom()::nextBytes))
        val expires = (verifiedAt ?: Instant.now()).plusSeconds(60L * 60 * 24 * 30)
        repository.insertSession(userId, deviceId, deviceName.take(120), TokenHash.sha256(token), expires, verifiedAt, provider)
        return DeviceSessionResponse(token, expires, userId)
    }
}
