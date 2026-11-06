package com.pokeailday.battle.api

import com.pokeailday.battle.domain.HgssCombatRules

data class CombatantState(
    val side: String,
    val name: String,
    val level: Int,
    val stats: List<Int>,
    val types: List<String>,
    var hp: Int,
    var status: String?,
    val stages: MutableMap<String, Int> = mutableMapOf(),
    val conditions: MutableMap<String, Int> = mutableMapOf(),
    val ability: BattleAbility? = null,
) {
    val maximumHP: Int get() = stats[0]

    fun stat(name: String): Int {
        val index = listOf("hp", "attack", "defense", "special-attack", "special-defense", "speed").indexOf(name)
        return HgssCombatRules.staged(stats[index], stages[name] ?: 0)
    }
}
