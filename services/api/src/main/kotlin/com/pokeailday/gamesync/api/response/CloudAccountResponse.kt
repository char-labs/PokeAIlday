package com.pokeailday.gamesync.api.response

import java.util.UUID

data class CloudAccountResponse(
    val userId: UUID,
    val githubLogin: String?,
    val providers: List<String>,
)
