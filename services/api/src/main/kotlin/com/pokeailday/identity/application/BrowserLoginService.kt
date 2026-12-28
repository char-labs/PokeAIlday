package com.pokeailday.identity.application

import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.GitHubOAuthProperties
import com.pokeailday.identity.api.request.ExchangeRequest
import com.pokeailday.identity.api.request.LoginAttemptRequest
import com.pokeailday.identity.api.response.DeviceSessionResponse
import com.pokeailday.identity.application.port.IdentityRepository
import com.pokeailday.identity.application.port.LoginAttempt
import com.pokeailday.identity.application.port.PendingLogin
import com.pokeailday.identity.application.port.ProviderFlow
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import org.springframework.web.server.ResponseStatusException
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import java.util.UUID

@Service
class BrowserLoginService(
    private val repository: IdentityRepository,
    private val sessions: DeviceSessionService,
    private val github: GitHubOAuthService,
    private val google: GoogleOAuthService,
    private val settings: GitHubOAuthProperties,
) {
    private val random = SecureRandom()
    private val secretPattern = Regex("[A-Za-z0-9_-]{43}")

    private fun secret(): String = Base64.getUrlEncoder().withoutPadding().encodeToString(ByteArray(32).also(random::nextBytes))

    // Burn a ticket even on failed proof or a linking conflict. Only the account/session write is transactional.
    fun exchange(request: ExchangeRequest): DeviceSessionResponse {
        val code = request.code
        val verifier = request.codeVerifier
        if (!code.startsWith("app.") && !code.startsWith("web.v2.")) {
            if (verifier != null) throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
            return sessions.exchange(code, request.deviceId)
        }
        val pending = repository.takePending(TokenHash.sha256(code)) ?: throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
        val attempt = pending.flow.attempt
        if (request.deviceId != pending.flow.deviceId || (attempt == null) != code.startsWith("web.v2.")) {
            throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
        }
        if (attempt != null) {
            if (verifier == null || !secretPattern.matches(verifier)) throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
            val digest = MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray())
            val challenge = Base64.getUrlEncoder().withoutPadding().encode(digest)
            if (!MessageDigest.isEqual(challenge, attempt.codeChallenge.toByteArray())) {
                throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
            }
        } else if (verifier != null) {
            throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
        }
        return sessions.issueVerified(pending)
    }

    private fun admit() {
        repository.lockOAuthStateAdmission()
        repository.deleteExpiredOAuthStates()
        if (!repository.hasOAuthStateCapacity(10_000)) throw ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS)
    }

    @Transactional
    fun create(
        body: LoginAttemptRequest,
        device: AuthenticatedDevice?,
    ): String {
        if (!secretPattern.matches(body.state) || !secretPattern.matches(body.codeChallenge) ||
            body.state == body.codeChallenge || body.deviceName.isBlank() || body.deviceName.length > 100
        ) {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST)
        }
        if (body.linkProvider != null) {
            if (body.linkProvider !in setOf("github", "google")) throw ResponseStatusException(HttpStatus.BAD_REQUEST)
            if (device?.deviceId != body.deviceId) throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
        } else if (device != null) {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST)
        }
        admit()
        val id = secret()
        repository.putAttempt(
            TokenHash.sha256(id),
            LoginAttempt(body.deviceId, body.deviceName, body.codeChallenge, body.state, body.linkProvider, device?.sessionId),
        )
        return id
    }

    @Transactional
    fun start(
        provider: String,
        id: String,
    ): String {
        if (!secretPattern.matches(id)) throw ResponseStatusException(HttpStatus.BAD_REQUEST)
        val attempt = repository.takeAttempt(TokenHash.sha256(id)) ?: throw ResponseStatusException(HttpStatus.GONE)
        if (attempt.linkProvider != null && attempt.linkProvider != provider) throw ResponseStatusException(HttpStatus.BAD_REQUEST)
        val flow = ProviderFlow(provider, attempt, attempt.deviceId, attempt.deviceName, "pokeailday://auth/callback", secret())
        return authorize(flow)
    }

    @Transactional
    fun startWeb(
        deviceId: UUID,
        deviceName: String,
        route: String,
    ): String {
        if (!settings.webLoginEnabled || route !in setOf("web", "web-en")) throw ResponseStatusException(HttpStatus.BAD_REQUEST)
        admit()
        return authorize(ProviderFlow("google", null, deviceId, deviceName.take(100), route, secret()))
    }

    private fun authorize(flow: ProviderFlow): String {
        val state = "v2." + secret()
        val url =
            when (flow.provider) {
                "github" -> github.authorize(state)
                "google" -> google.authorize(state, flow.nonce)
                else -> throw ResponseStatusException(HttpStatus.BAD_REQUEST)
            }
        repository.putFlow(TokenHash.sha256(state), flow)
        return url
    }

    // Consume the provider state before making network calls. No device session is issued here.
    fun callback(
        provider: String,
        state: String,
        code: String?,
    ): String {
        val flow = repository.takeFlow(TokenHash.sha256(state)) ?: throw ResponseStatusException(HttpStatus.BAD_REQUEST)
        if (flow.provider != provider) throw ResponseStatusException(HttpStatus.BAD_REQUEST)
        val attempt = flow.attempt
        val webPath = if (flow.callbackUri == "web-en") "/en/" else "/"

        fun failure(reason: String) =
            if (attempt == null) {
                "$webPath#dashboard-error=$reason"
            } else {
                "${flow.callbackUri}?error=$reason&state=${attempt.state}"
            }
        if (code.isNullOrBlank()) return failure("access_denied")
        val pending =
            try {
                if (provider == "google") {
                    PendingLogin(flow, google.subject(code, flow.nonce), null)
                } else {
                    val (id, login) = github.identity(code, state)
                    PendingLogin(flow, id.toString(), login)
                }
            } catch (_: Exception) {
                return failure("authentication_failed")
            }
        val ticket = (if (attempt == null) "web.v2." else "app.") + secret()
        try {
            repository.putPending(TokenHash.sha256(ticket), pending)
        } catch (_: ResponseStatusException) {
            return failure("authentication_failed")
        }
        return if (attempt == null) {
            "$webPath#dashboard-code=$ticket"
        } else {
            "${flow.callbackUri}?code=$ticket&state=${attempt.state}"
        }
    }
}
