package com.pokeailday.identity

import org.springframework.boot.context.properties.ConfigurationProperties

@ConfigurationProperties("pokeailday.github")
data class GitHubOAuthProperties(
    val clientId: String = "",
    val clientSecret: String = "",
    val callbackUrl: String = "",
    val webLoginEnabled: Boolean = false,
) {
    override fun toString(): String = "GitHubOAuthProperties(redacted)"
}
