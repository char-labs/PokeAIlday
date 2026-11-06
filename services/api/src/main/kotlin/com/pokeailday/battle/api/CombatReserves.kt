package com.pokeailday.battle.api

/** Living replacement counts, excluding the active combatants supplied to the engine. */
data class CombatReserves(
    val player: Int = 0,
    val opponent: Int = 0,
) {
    init {
        require(player >= 0 && opponent >= 0)
    }

    fun hasReplacement(side: String): Boolean =
        when (side) {
            "player" -> player > 0
            "opponent" -> opponent > 0
            else -> false
        }
}
