package com.pokeailday.identity.application.port

import java.util.UUID

data class PendingLogin(
    val flow: ProviderFlow,
    val subject: String,
    val githubLogin: String?,
    val existingOwner: UUID? = null,
)
