package com.pokeailday.identity

import org.springframework.beans.factory.annotation.Value
import org.springframework.http.HttpHeaders
import org.springframework.http.MediaType
import org.springframework.http.HttpStatus
import org.springframework.jdbc.core.JdbcTemplate
import org.springframework.stereotype.Controller
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.servlet.view.RedirectView
import org.springframework.web.client.RestClient
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.ObjectMapper
import java.security.SecureRandom
import java.time.Instant
import java.util.Base64
import java.util.UUID

@Controller
@RequestMapping("/v1/auth/github")
class GitHubOAuthController(
    private val jdbc: JdbcTemplate,
    private val mapper: ObjectMapper,
    @Value("\${pokeailday.github.client-id:}") private val clientId: String,
    @Value("\${pokeailday.github.client-secret:}") private val clientSecret: String,
    @Value("\${pokeailday.github.callback-url:}") private val callbackUrl: String,
) {
    private val http = RestClient.create()

    @GetMapping("/start")
    fun start(
        @RequestParam deviceId: UUID,
        @RequestParam deviceName: String,
        @RequestParam(defaultValue = "pokeailday://auth/callback") callbackUri: String,
    ): RedirectView {
        requireConfigured()
        if (callbackUri != "pokeailday://auth/callback") {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Unsupported OAuth callback URI")
        }
        val state = randomSecret()
        jdbc.update(
            "INSERT INTO oauth_states(state_hash, device_id, device_name, callback_uri, expires_at) VALUES (?, ?, ?, ?, ?)",
            DeviceSessionFilter.sha256(state), deviceId, deviceName.take(120), callbackUri, Instant.now().plusSeconds(600),
        )
        val authorization = org.springframework.web.util.UriComponentsBuilder
            .fromUriString("https://github.com/login/oauth/authorize")
            .queryParam("client_id", clientId)
            .queryParam("redirect_uri", callbackUrl)
            .queryParam("scope", "read:user")
            .queryParam("state", state)
            .build().encode().toUriString()
        return RedirectView(authorization)
    }

    @GetMapping("/callback")
    fun callback(@RequestParam code: String, @RequestParam state: String): RedirectView {
        requireConfigured()
        val stateRow = jdbc.query(
            """DELETE FROM oauth_states WHERE state_hash = ? AND expires_at > CURRENT_TIMESTAMP
               RETURNING device_id, device_name, callback_uri""".trimIndent(),
            { rs, _ -> Triple(rs.getObject("device_id", UUID::class.java), rs.getString("device_name"), rs.getString("callback_uri")) },
            DeviceSessionFilter.sha256(state),
        ).firstOrNull() ?: return RedirectView("pokeailday://auth/callback?error=invalid_state")

        val tokenResponse = http.post().uri("https://github.com/login/oauth/access_token")
            .contentType(MediaType.APPLICATION_JSON).accept(MediaType.APPLICATION_JSON)
            .body(mapOf("client_id" to clientId, "client_secret" to clientSecret, "code" to code, "redirect_uri" to callbackUrl, "state" to state))
            .retrieve().body(String::class.java) ?: error("GitHub token exchange failed")
        val githubToken = mapper.readTree(tokenResponse).path("access_token").asText("")
        require(githubToken.isNotBlank())
        val profileText = http.get().uri("https://api.github.com/user")
            .header(HttpHeaders.AUTHORIZATION, "Bearer $githubToken")
            .header(HttpHeaders.ACCEPT, "application/vnd.github+json")
            .retrieve().body(String::class.java) ?: error("GitHub profile lookup failed")
        val profile = mapper.readTree(profileText)
        val githubId = profile.path("id").asLong()
        val login = profile.path("login").asText().take(100)
        require(githubId > 0 && login.isNotBlank())
        val userId = jdbc.query(
            """INSERT INTO app_users(id, github_user_id, github_login) VALUES (?, ?, ?)
               ON CONFLICT (github_user_id) DO UPDATE SET github_login = EXCLUDED.github_login, updated_at = CURRENT_TIMESTAMP
               RETURNING id""".trimIndent(),
            { rs, _ -> rs.getObject("id", UUID::class.java) }, UUID.randomUUID(), githubId, login,
        ).single()
        val oneTimeCode = randomSecret()
        jdbc.update(
            "INSERT INTO login_codes(code_hash, user_id, device_id, device_name, expires_at) VALUES (?, ?, ?, ?, ?)",
            DeviceSessionFilter.sha256(oneTimeCode), userId, stateRow.first, stateRow.second, Instant.now().plusSeconds(120),
        )
        return RedirectView("${stateRow.third}?code=$oneTimeCode")
    }

    private fun requireConfigured() {
        if (clientId.isBlank() || clientSecret.isBlank() || !callbackUrl.startsWith("https://")) {
            throw ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "GitHub OAuth is not configured")
        }
    }

    private fun randomSecret(): String = Base64.getUrlEncoder().withoutPadding().encodeToString(ByteArray(32).also(SecureRandom()::nextBytes))
}
