package com.pokeailday.identity.application

import com.pokeailday.identity.GitHubOAuthProperties
import org.springframework.http.HttpHeaders
import org.springframework.http.MediaType
import org.springframework.stereotype.Component
import org.springframework.web.client.RestClient
import tools.jackson.databind.ObjectMapper

@Component
class GitHubOAuthStrategy(
    private val properties: GitHubOAuthProperties,
    private val http: RestClient,
    private val mapper: ObjectMapper,
) : OAuthStrategy {
    override val provider = "github"
    override val clientId get() = properties.clientId
    override val callbackUrl get() = properties.callbackUrl
    override val hasSecret get() = properties.clientSecret.isNotBlank()

    override fun authorizationUrl(state: String): String =
        authorization("https://github.com/login/oauth/authorize", state)
            .queryParam("scope", "read:user")
            .build()
            .encode()
            .toUriString()

    override fun authenticate(
        code: String,
        state: String,
    ): OAuthIdentity {
        val tokenResponse =
            http
                .post()
                .uri("https://github.com/login/oauth/access_token")
                .contentType(MediaType.APPLICATION_JSON)
                .accept(MediaType.APPLICATION_JSON)
                .body(
                    mapOf(
                        "client_id" to clientId,
                        "client_secret" to properties.clientSecret,
                        "code" to code,
                        "redirect_uri" to callbackUrl,
                        "state" to state,
                    ),
                ).retrieve()
                .body(String::class.java) ?: throw IllegalArgumentException("GitHub token exchange failed")
        val githubToken = mapper.readTree(tokenResponse).path("access_token").asString("")
        require(githubToken.isNotBlank())
        val profileText =
            http
                .get()
                .uri("https://api.github.com/user")
                .header(HttpHeaders.AUTHORIZATION, "Bearer $githubToken")
                .header(HttpHeaders.ACCEPT, "application/vnd.github+json")
                .retrieve()
                .body(String::class.java) ?: throw IllegalArgumentException("GitHub profile lookup failed")
        val profile = mapper.readTree(profileText)
        val githubId = profile.path("id").asLong()
        val login = profile.path("login").asString("").take(100)
        require(githubId > 0 && login.isNotBlank())
        return OAuthIdentity(githubId.toString(), login)
    }
}
