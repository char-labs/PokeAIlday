package com.pokeailday.identity.application.port

import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.api.response.DeviceInfoResponse
import java.time.Instant
import java.util.UUID

interface IdentityRepository {
    fun lockExistingAccount(userId: UUID): Boolean

    fun deleteAccount(userId: UUID)

    fun consumeLoginCode(hash: String): Triple<UUID, UUID, String>?

    fun revokeToken(
        sessionId: UUID,
        hash: String,
    ): Boolean

    fun deviceName(sessionId: UUID): String

    fun sessions(userId: UUID): List<DeviceInfoResponse>

    fun revokeSession(sessionId: UUID)

    fun revokeDevice(
        userId: UUID,
        deviceId: UUID,
    ): Int

    fun insertSession(
        userId: UUID,
        deviceId: UUID,
        deviceName: String,
        tokenHash: String,
        expires: Instant,
    )

    fun authenticate(hash: String): AuthenticatedDevice?

    fun touch(sessionId: UUID)

    fun lockOAuthStateAdmission()

    fun deleteExpiredOAuthStates()

    fun hasOAuthStateCapacity(maximum: Int): Boolean

    fun insertOAuthState(
        hash: String,
        deviceId: UUID,
        deviceName: String,
        callbackUri: String,
        expires: Instant,
    )

    fun consumeOAuthState(hash: String): Triple<UUID, String, String>?

    fun upsertGitHubUser(
        githubId: Long,
        login: String,
    ): UUID

    fun insertLoginCode(
        hash: String,
        userId: UUID,
        deviceId: UUID,
        deviceName: String,
        expires: Instant,
    )
}
