package com.pokeailday.gamesync.api.request

import java.util.UUID

data class CloudTradeRequest(
    val action: String,
    val peer: UUID? = null,
    val pokemon: UUID? = null,
    val version: Long? = null,
)
