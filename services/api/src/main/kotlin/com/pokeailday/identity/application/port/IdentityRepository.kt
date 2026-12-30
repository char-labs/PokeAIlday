package com.pokeailday.identity.application.port

import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.api.response.DeviceInfoResponse
import com.pokeailday.identity.application.LoginGrant
import com.pokeailday.identity.application.OAuthAttempt
import java.time.Instant
import java.util.UUID

interface IdentityRepository {
    fun lockExistingAccount(userId: UUID): Boolean

    fun deleteAccount(userId: UUID)

    fun consumeLoginCode(hash: String): LoginGrant?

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
        verifiedAt: Instant? = null,
        loginProvider: String? = null,
    )

    fun authenticate(hash: String): AuthenticatedDevice?

    fun touch(sessionId: UUID)

    fun lockOAuthStateAdmission()

    fun deleteExpiredOAuthStates()

    fun hasOAuthStateCapacity(maximum: Int): Boolean

    fun insertOAuthState(
        provider: String,
        hash: String,
        deviceId: UUID,
        deviceName: String,
        callbackUri: String,
        expires: Instant,
        linkOwner: AuthenticatedDevice? = null,
    )

    fun consumeOAuthState(
        provider: String,
        hash: String,
    ): OAuthAttempt?

    fun linkRevision(owner: UUID): Long

    fun unlinkProvider(
        owner: UUID,
        provider: String,
        replacement: String,
    )

    fun linkedProviders(userId: UUID): List<String>

    fun lockActiveSession(
        principal: AuthenticatedDevice,
        verifiedSince: Instant? = null,
    ): Boolean

    fun insertLinkCode(
        principal: AuthenticatedDevice,
        provider: String,
        subject: String,
        hash: String,
        expires: Instant,
    )

    fun consumeLinkCode(
        principal: AuthenticatedDevice,
        provider: String,
        hash: String,
    ): String?

    fun attachIdentity(
        owner: UUID,
        provider: String,
        subject: String,
    ): Boolean

    fun upsertUser(
        provider: String,
        subject: String,
        displayName: String?,
    ): UUID?

    fun insertLoginCode(
        hash: String,
        userId: UUID,
        deviceId: UUID,
        deviceName: String,
        expires: Instant,
        loginProvider: String? = null,
    )
}
