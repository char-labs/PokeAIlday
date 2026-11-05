package com.pokeailday.gamesync.api.request

import java.util.UUID

data class GameCommandRequest(
    val commandId: UUID,
    val expectedVersion: Long,
    val action: String,
    val item: String? = null,
    val pokemonId: UUID? = null,
    val moveSlot: Int? = null,
    val controlGeneration: Long? = null,
)
