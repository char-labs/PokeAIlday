package com.pokeailday.identity.application

import org.springframework.http.HttpStatus
import org.springframework.web.server.ResponseStatusException
import org.springframework.web.util.UriComponentsBuilder

interface OAuthStrategy {
    val provider: String
    val clientId: String
    val callbackUrl: String
    val hasSecret: Boolean

    fun checkConfiguration() {
        if (clientId.isBlank() || !hasSecret || !callbackUrl.startsWith("https://")) {
            throw ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "OAuth is not configured")
        }
    }

    fun authorization(
        endpoint: String,
        state: String,
    ): UriComponentsBuilder =
        UriComponentsBuilder
            .fromUriString(endpoint)
            .queryParam("client_id", clientId)
            .queryParam("redirect_uri", callbackUrl)
            .queryParam("response_type", "code")
            .queryParam("state", state)

    fun authorizationUrl(state: String): String

    fun authenticate(
        code: String,
        state: String,
    ): OAuthIdentity
}
