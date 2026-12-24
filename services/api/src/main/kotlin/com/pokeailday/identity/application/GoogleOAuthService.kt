package com.pokeailday.identity.application

import com.pokeailday.identity.GoogleOAuthProperties
import org.springframework.http.HttpStatus
import org.springframework.http.MediaType
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder
import org.springframework.stereotype.Service
import org.springframework.util.LinkedMultiValueMap
import org.springframework.web.client.RestClient
import org.springframework.web.server.ResponseStatusException
import org.springframework.web.util.UriComponentsBuilder
import tools.jackson.databind.ObjectMapper
import java.time.Instant

@Service
class GoogleOAuthService(
    private val properties: GoogleOAuthProperties,
    private val mapper: ObjectMapper,
) {
    private val http = RestClient.create()
    private val decoder by lazy {
        NimbusJwtDecoder.withJwkSetUri("https://www.googleapis.com/oauth2/v3/certs").build()
    }

    fun authorize(
        state: String,
        nonce: String,
    ): String {
        if (properties.clientId.isBlank() || properties.clientSecret.isBlank() || !properties.callbackUrl.startsWith("https://")) {
            throw ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "Google OAuth is not configured")
        }
        return UriComponentsBuilder
            .fromUriString("https://accounts.google.com/o/oauth2/v2/auth")
            .queryParam("client_id", properties.clientId)
            .queryParam("redirect_uri", properties.callbackUrl)
            .queryParam("response_type", "code")
            .queryParam("scope", "openid")
            .queryParam("prompt", "select_account")
            .queryParam("state", state)
            .queryParam("nonce", nonce)
            .build()
            .encode()
            .toUriString()
    }

    fun subject(
        code: String,
        nonce: String,
    ): String {
        val form =
            LinkedMultiValueMap<String, String>().apply {
                add("grant_type", "authorization_code")
                add("client_id", properties.clientId)
                add("client_secret", properties.clientSecret)
                add("redirect_uri", properties.callbackUrl)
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
        // Nimbus verifies the RS256 signature against Google's keys and checks the timestamps.
        val jwt = decoder.decode(token)
        require(jwt.getClaimAsString("iss") in setOf("https://accounts.google.com", "accounts.google.com"))
        require(jwt.audience == listOf(properties.clientId))
        require(!jwt.hasClaim("azp") || jwt.getClaimAsString("azp") == properties.clientId)
        require(jwt.getClaimAsString("nonce") == nonce && requireNotNull(jwt.expiresAt).isAfter(Instant.now()))
        return requireNotNull(jwt.subject).also { require(it.isNotBlank() && it.length <= 255) }
    }
}
