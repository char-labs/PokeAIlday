package com.pokeailday.battle.api

data class MoveExecution(
    val consumedPP: Boolean,
    val events: List<CombatEvent>,
    val escaped: Boolean = false,
)
