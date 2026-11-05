package com.pokeailday.gamesync.api.response

import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import java.util.UUID

data class PvpParticipantResponse(
    val owner: UUID,
    val pokemon: SavePokemon,
    val submitted: Boolean,
)
