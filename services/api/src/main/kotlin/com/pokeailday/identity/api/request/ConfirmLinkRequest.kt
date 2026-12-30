package com.pokeailday.identity.api.request

data class ConfirmLinkRequest(
    val linkCode: String,
) {
    override fun toString(): String = "ConfirmLinkRequest(redacted)"
}
