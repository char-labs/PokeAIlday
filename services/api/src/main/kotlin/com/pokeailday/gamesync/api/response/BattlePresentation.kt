package com.pokeailday.gamesync.api.response

import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveWeather
import java.util.UUID

/** Receipt metadata only. Never a client-controlled save field. */
data class BattlePresentation(
    val id: UUID,
    val player: SavePokemon,
    val opponent: SavePokemon,
    val events: List<BattleVisualEvent>,
    val initialWeather: SaveWeather? = null,
    val gymId: String? = null,
)
