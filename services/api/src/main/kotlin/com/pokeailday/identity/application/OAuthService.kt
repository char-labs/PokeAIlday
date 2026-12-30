package com.pokeailday.identity.application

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
        val strategy = strategy(provider)
        if (callbackUri != "pokeailday://auth/callback") {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Unsupported OAuth callback URI")
        }
        val state = randomSecret()
        transaction.executeWithoutResult {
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

        if (code.isNullOrBlank()) return "${stateRow.third}?error=access_denied"
        // Keep provider calls outside database transactions and never forward tokens or upstream errors.
        val identity =
            try {
                strategy.authenticate(code, state)
            } catch (_: RuntimeException) {
                return "${stateRow.third}?error=authentication_failed"
            }
        val oneTimeCode = randomSecret()
        transaction.executeWithoutResult {
            val userId = repository.upsertUser(provider, identity.subject, identity.displayName)
            repository.insertLoginCode(
                TokenHash.sha256(oneTimeCode),
                userId,
                stateRow.first,
                stateRow.second,
                Instant.now().plusSeconds(120),
            )
        }
        return "${stateRow.third}?code=$oneTimeCode"
    }

    private fun randomSecret(): String =
        Base64.getUrlEncoder().withoutPadding().encodeToString(ByteArray(32).also(SecureRandom()::nextBytes))

    private companion object {
        const val MAXIMUM_OAUTH_STATES = 10_000
    }
}
