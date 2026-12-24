package com.pokeailday.identity.application

import com.pokeailday.identity.GitHubOAuthProperties
import com.pokeailday.identity.application.port.IdentityRepository
import org.springframework.http.HttpHeaders
import org.springframework.http.HttpStatus
import org.springframework.http.MediaType
import org.springframework.scheduling.annotation.Scheduled
import org.springframework.stereotype.Service
import org.springframework.transaction.PlatformTransactionManager
import org.springframework.transaction.TransactionDefinition
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.client.RestClient
import org.springframework.web.server.ResponseStatusException
import org.springframework.web.util.UriComponentsBuilder
import tools.jackson.databind.ObjectMapper
import java.security.SecureRandom
import java.time.Instant
import java.util.Base64
import java.util.UUID

@Service
class GitHubOAuthService(
    private val repository: IdentityRepository,
    private val mapper: ObjectMapper,
    private val properties: GitHubOAuthProperties,
    transactionManager: PlatformTransactionManager,
) {
    private val clientId get() = properties.clientId
    private val clientSecret get() = properties.clientSecret
    private val callbackUrl get() = properties.callbackUrl
    private val http = RestClient.create()
    private val admissionTransaction =
        TransactionTemplate(transactionManager).apply {
            isolationLevel = TransactionDefinition.ISOLATION_READ_COMMITTED
        }

    fun start(
        deviceId: UUID,
        deviceName: String,
        callbackUri: String,
        browserOnly: Boolean = false,
    ): String {
        requireConfigured()
        val web = properties.webLoginEnabled && callbackUri in setOf("web", "web-en")
        if (!web && (browserOnly || callbackUri != "pokeailday://auth/callback")) {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Unsupported OAuth callback URI")
        }
        val state = randomSecret()
        admissionTransaction.executeWithoutResult {
            // Serialize admissions across API instances before reading the shared capacity.
            repository.lockOAuthStateAdmission()
            repository.deleteExpiredOAuthStates()
            if (!repository.hasOAuthStateCapacity(MAXIMUM_OAUTH_STATES)) {
                throw ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS, "Too many pending OAuth requests")
            }
            repository.insertOAuthState(
                TokenHash.sha256(state),
                deviceId,
                deviceName.take(120),
                callbackUri,
                Instant.now().plusSeconds(600),
            )
        }
        return authorize(state)
    }

    fun authorize(state: String): String {
        requireConfigured()
        val authorization =
            UriComponentsBuilder
                .fromUriString("https://github.com/login/oauth/authorize")
                .queryParam("client_id", clientId)
                .queryParam("redirect_uri", callbackUrl)
                .queryParam("scope", "read:user")
                .queryParam("state", state)
                .build()
                .encode()
                .toUriString()
        return authorization
    }

    @Scheduled(fixedDelay = 60_000)
    fun deleteExpiredStates() = repository.deleteExpiredOAuthStates()

    fun callback(
        code: String,
        state: String,
    ): String {
        requireConfigured()
        val stateRow =
            repository.consumeOAuthState(TokenHash.sha256(state))
                ?: return "pokeailday://auth/callback?error=invalid_state"

        val (githubId, login) = identity(code, state)
        val userId = repository.upsertGitHubUser(githubId, login)
        val webRoute =
            when (stateRow.third) {
                "web" -> "/"
                "web-en" -> "/en/"
                "pokeailday://auth/callback" -> null
                else -> throw ResponseStatusException(HttpStatus.BAD_REQUEST)
            }
        val oneTimeCode = if (webRoute == null) randomSecret() else "web." + randomSecret()
        repository.insertLoginCode(
            TokenHash.sha256(oneTimeCode),
            userId,
            stateRow.first,
            stateRow.second,
            Instant.now().plusSeconds(120),
        )
        return if (webRoute == null) "pokeailday://auth/callback?code=$oneTimeCode" else "$webRoute#dashboard-code=$oneTimeCode"
    }

    fun identity(
        code: String,
        state: String,
    ): Pair<Long, String> {
        requireConfigured()
        val tokenResponse =
            http
                .post()
                .uri("https://github.com/login/oauth/access_token")
                .contentType(MediaType.APPLICATION_JSON)
                .accept(MediaType.APPLICATION_JSON)
                .body(
                    mapOf(
                        "client_id" to clientId,
                        "client_secret" to clientSecret,
                        "code" to code,
                        "redirect_uri" to callbackUrl,
                        "state" to state,
                    ),
                ).retrieve()
                .body(String::class.java) ?: error("GitHub token exchange failed")
        val githubToken = mapper.readTree(tokenResponse).path("access_token").asString("")
        require(githubToken.isNotBlank())
        val profileText =
            http
                .get()
                .uri("https://api.github.com/user")
                .header(HttpHeaders.AUTHORIZATION, "Bearer $githubToken")
                .header(HttpHeaders.ACCEPT, "application/vnd.github+json")
                .retrieve()
                .body(String::class.java) ?: error("GitHub profile lookup failed")
        val profile = mapper.readTree(profileText)
        val githubId = profile.path("id").asLong()
        val login = profile.path("login").asString().take(100)
        require(githubId > 0 && login.isNotBlank())
        return githubId to login
    }

    private fun requireConfigured() {
        if (clientId.isBlank() || clientSecret.isBlank() || !callbackUrl.startsWith("https://")) {
            throw ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "GitHub OAuth is not configured")
        }
    }

    private fun randomSecret(): String =
        Base64.getUrlEncoder().withoutPadding().encodeToString(ByteArray(32).also(SecureRandom()::nextBytes))

    private companion object {
        const val MAXIMUM_OAUTH_STATES = 10_000
    }
}
