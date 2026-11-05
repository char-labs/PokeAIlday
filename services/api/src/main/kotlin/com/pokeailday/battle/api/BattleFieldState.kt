package com.pokeailday.battle.api

/** Shared field state, owned and persisted by the battle rather than either combatant. */
data class BattleFieldState(
    var weather: BattleWeather? = null,
    var remainingTurns: Int = 0,
)
