package com.pokeailday.identity

import org.springframework.boot.context.properties.ConfigurationProperties

@ConfigurationProperties("pokeailday.google")
data class GoogleOAuthProperties(
    val clientId: String = "",
    val clientSecret: String = "",
    val callbackUrl: String = "",
) {
    override fun toString(): String = "GoogleOAuthProperties(redacted)"
}
