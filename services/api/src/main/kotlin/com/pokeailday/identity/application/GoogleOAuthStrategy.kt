package com.pokeailday.identity.application

import com.pokeailday.identity.GoogleOAuthProperties
import org.springframework.http.MediaType
import org.springframework.security.oauth2.jwt.JwtDecoder
import org.springframework.stereotype.Component
import org.springframework.util.LinkedMultiValueMap
import org.springframework.web.client.RestClient
import tools.jackson.databind.ObjectMapper
import java.time.Instant

@Component
class GoogleOAuthStrategy(
    private val properties: GoogleOAuthProperties,
    private val http: RestClient,
    private val mapper: ObjectMapper,
    private val googleIdTokens: JwtDecoder,
) : OAuthStrategy {
    override val provider = "google"
    override val clientId get() = properties.clientId
    override val callbackUrl get() = properties.callbackUrl
    override val hasSecret get() = properties.clientSecret.isNotBlank()

    private fun nonce(state: String) = TokenHash.sha256("google:$state")

    override fun authorizationUrl(state: String): String =
        authorization("https://accounts.google.com/o/oauth2/v2/auth", state)
            .queryParam("scope", "openid")
            .queryParam("nonce", nonce(state))
            .build()
            .encode()
            .toUriString()

    override fun authenticate(
        code: String,
        state: String,
    ): OAuthIdentity {
        val form =
            LinkedMultiValueMap<String, String>().apply {
                add("client_id", clientId)
                add("client_secret", properties.clientSecret)
                add("redirect_uri", callbackUrl)
                add("grant_type", "authorization_code")
                add("code", code)
            }
        val response =
            http
                .post()
                .uri("https://oauth2.googleapis.com/token")
                .contentType(MediaType.APPLICATION_FORM_URLENCODED)
                .body(form)
                .retrieve()
                .body(String::class.java)
        val token = mapper.readTree(requireNotNull(response)).path("id_token").asString("")
        require(token.isNotBlank())
        val jwt = googleIdTokens.decode(token)
        require(jwt.getClaimAsString("iss") in setOf("accounts.google.com", "https://accounts.google.com"))
        require(jwt.audience == listOf(clientId))
        require(!jwt.hasClaim("azp") || jwt.getClaimAsString("azp") == clientId)
        require(jwt.expiresAt?.isAfter(Instant.now()) == true)
        require(jwt.issuedAt?.isAfter(Instant.now().plusSeconds(60)) == false)
        require(jwt.getClaimAsString("nonce") == nonce(state))
        return OAuthIdentity(requireNotNull(jwt.subject))
    }
}
