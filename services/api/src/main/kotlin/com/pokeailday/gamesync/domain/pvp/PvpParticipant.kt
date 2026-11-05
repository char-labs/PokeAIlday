package com.pokeailday.gamesync.domain.pvp

import com.pokeailday.battle.api.CombatantState
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import java.util.UUID

data class PvpParticipant(
    val owner: UUID,
    val original: SavePokemon,
    val pokemon: SavePokemon,
    val fighter: CombatantState,
    val consumed: MutableMap<String, Int> = mutableMapOf(),
)
