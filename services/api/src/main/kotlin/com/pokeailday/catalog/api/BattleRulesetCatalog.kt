package com.pokeailday.catalog.api

interface BattleRulesetCatalog {
    fun get(version: String): BattleRuleset
}

data class BattleRuleset(
    val version: String,
    val playerHitPoints: Int,
    val opponentHitPoints: Int,
    val minimumStrikeDamage: Int,
    val maximumStrikeDamage: Int,
)
