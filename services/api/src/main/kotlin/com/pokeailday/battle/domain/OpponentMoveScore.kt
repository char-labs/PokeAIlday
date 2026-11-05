package com.pokeailday.battle.domain
import com.pokeailday.battle.api.OpponentMoveOption

internal data class OpponentMoveScore(
    val option: OpponentMoveOption,
    val weightedDamageUnits: Long,
    val effectiveness: Int,
    val accuracy: Int,
)
