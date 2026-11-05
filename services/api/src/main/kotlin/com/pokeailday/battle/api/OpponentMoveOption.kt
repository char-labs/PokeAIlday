package com.pokeailday.battle.api
import com.pokeailday.catalog.api.MoveDefinition

data class OpponentMoveOption(
    val slot: Int,
    val move: MoveDefinition,
    val pp: Int,
)
