package com.pokeailday.identity.api.response

data class LinkStartResponse(
    val authorizationUrl: String,
) {
    override fun toString(): String = "LinkStartResponse(redacted)"
}
