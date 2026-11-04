package com.pokeailday.battle.domain

data class BattleCommandResult(
    val snapshot: BattleSnapshot,
    val events: List<BattleEvent>,
    val replayed: Boolean,
)
