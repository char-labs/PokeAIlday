package com.pokeailday.identity.application

import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.application.port.IdentityRepository
import org.springframework.http.HttpStatus
import org.springframework.scheduling.annotation.Scheduled
import org.springframework.stereotype.Service
import org.springframework.transaction.PlatformTransactionManager
import org.springframework.transaction.TransactionDefinition
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.server.ResponseStatusException
import java.security.SecureRandom
import java.time.Instant
import java.util.Base64
import java.util.UUID

@Service
class OAuthService(
    private val repository: IdentityRepository,
    strategies: List<OAuthStrategy>,
    transactionManager: PlatformTransactionManager,
) {
    private val providers = strategies.associateBy { it.provider }.also { require(it.size == strategies.size) }

    private fun strategy(provider: String): OAuthStrategy {
        val strategy = providers[provider] ?: throw ResponseStatusException(HttpStatus.NOT_FOUND)
        strategy.checkConfiguration()
        return strategy
    }

    private val transaction =
        TransactionTemplate(transactionManager).apply {
            isolationLevel = TransactionDefinition.ISOLATION_READ_COMMITTED
        }

    fun start(
        provider: String,
        deviceId: UUID,
        deviceName: String,
        callbackUri: String,
    ): String {
        if (callbackUri != "pokeailday://auth/callback") {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Unsupported OAuth callback URI")
        }
        return begin(provider, deviceId, deviceName, callbackUri, null)
    }

    fun linkedProviders(principal: AuthenticatedDevice): List<String> = repository.linkedProviders(principal.userId)

    fun startLink(
        provider: String,
        principal: AuthenticatedDevice,
    ): String = begin(provider, principal.deviceId, "Link", "pokeailday://auth/callback", principal)

    private fun begin(
        provider: String,
        deviceId: UUID,
        deviceName: String,
        callbackUri: String,
        linkOwner: AuthenticatedDevice?,
    ): String {
        val strategy = strategy(provider)
        val state = randomSecret()
        transaction.executeWithoutResult {
            if (linkOwner != null) {
                if (!repository.lockExistingAccount(linkOwner.userId) ||
                    !repository.lockActiveSession(linkOwner, Instant.now().minusSeconds(600))
                ) {
                    throw ResponseStatusException(HttpStatus.FORBIDDEN, "Recent sign-in required")
                }
                if (provider in linkedProviders(linkOwner)) {
                    throw ResponseStatusException(HttpStatus.CONFLICT, "Provider already linked")
                }
            }
            // Serialize admissions across API instances before reading the shared capacity.
            repository.lockOAuthStateAdmission()
            repository.deleteExpiredOAuthStates()
            if (!repository.hasOAuthStateCapacity(MAXIMUM_OAUTH_STATES)) {
                throw ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS, "Too many pending OAuth requests")
            }
            repository.insertOAuthState(
                provider,
                TokenHash.sha256(state),
                deviceId,
                deviceName.take(120),
                callbackUri,
                Instant.now().plusSeconds(600),
                linkOwner,
            )
        }
        return strategy.authorizationUrl(state)
    }

    @Scheduled(fixedDelay = 60_000)
    fun deleteExpiredStates() = repository.deleteExpiredOAuthStates()

    fun callback(
        provider: String,
        code: String?,
        state: String,
    ): String {
        val strategy = strategy(provider)
        val stateRow =
            repository.consumeOAuthState(provider, TokenHash.sha256(state))
                ?: return "pokeailday://auth/callback?error=invalid_state"

        if (code.isNullOrBlank()) return "${stateRow.callbackUri}?error=access_denied"
        // Keep provider calls outside database transactions and never forward tokens or upstream errors.
        val identity =
            try {
                strategy.authenticate(code, state)
            } catch (_: RuntimeException) {
                return "${stateRow.callbackUri}?error=authentication_failed"
            }
        val oneTimeCode = randomSecret()
        val principal = stateRow.linkOwner
        if (principal != null) {
            val issued =
                transaction.execute {
                    if (!lockSession(principal) || repository.linkRevision(principal.userId) != stateRow.linkRevision) {
                        return@execute false
                    }
                    repository.insertLinkCode(
                        principal,
                        provider,
                        identity.subject,
                        TokenHash.sha256(oneTimeCode),
                        Instant.now().plusSeconds(120),
                    )
                    true
                }
            return if (issued == true) "${stateRow.callbackUri}?linkCode=$oneTimeCode" else "${stateRow.callbackUri}?error=invalid_state"
        }
        val issued =
            transaction.execute {
                val userId = repository.upsertUser(provider, identity.subject, identity.displayName) ?: return@execute false
                repository.insertLoginCode(
                    TokenHash.sha256(oneTimeCode),
                    userId,
                    stateRow.deviceId,
                    stateRow.deviceName,
                    Instant.now().plusSeconds(120),
                    provider,
                )
                true
            }
        return if (issued == true) "${stateRow.callbackUri}?code=$oneTimeCode" else "${stateRow.callbackUri}?error=invalid_state"
    }

    fun unlink(
        provider: String,
        principal: AuthenticatedDevice,
    ) {
        if (provider !in providers) throw ResponseStatusException(HttpStatus.NOT_FOUND)
        transaction.executeWithoutResult {
            // All identity mutations take the same account lock before counting or changing providers.
            if (!lockSession(principal)) throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
            val linked = linkedProviders(principal)
            if (provider !in linked) throw ResponseStatusException(HttpStatus.NOT_FOUND)
            val remaining =
                linked.firstOrNull { it != provider }
                    ?: throw ResponseStatusException(HttpStatus.CONFLICT, "Cannot remove the last login provider")
            if (!repository.lockActiveSession(principal, Instant.now().minusSeconds(600))) {
                throw ResponseStatusException(HttpStatus.FORBIDDEN, "Recent sign-in required")
            }
            strategy(remaining)
            repository.unlinkProvider(principal.userId, provider, remaining)
        }
    }

    private fun lockSession(principal: AuthenticatedDevice): Boolean =
        repository.lockExistingAccount(principal.userId) && repository.lockActiveSession(principal)

    fun confirmLink(
        provider: String,
        principal: AuthenticatedDevice,
        code: String,
    ) {
        if (provider !in providers) throw ResponseStatusException(HttpStatus.NOT_FOUND)
        val attached =
            transaction.execute {
                if (!lockSession(principal)) throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
                val subject =
                    repository.consumeLinkCode(principal, provider, TokenHash.sha256(code))
                        ?: throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid link code")
                repository.attachIdentity(principal.userId, provider, subject)
            }
        // Return a conflict only after committing the consumption of the one-time code.
        if (attached != true) throw ResponseStatusException(HttpStatus.CONFLICT, "Identity or provider already linked")
    }

    private fun randomSecret(): String =
        Base64.getUrlEncoder().withoutPadding().encodeToString(ByteArray(32).also(SecureRandom()::nextBytes))

    private companion object {
        const val MAXIMUM_OAUTH_STATES = 10_000
    }
}
