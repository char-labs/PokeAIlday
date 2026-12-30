package com.pokeailday.identity.application

data class OAuthIdentity(
    val subject: String,
    val displayName: String? = null,
) {
    init {
        require(subject.isNotBlank() && subject.length <= 255)
    }
}
