package com.pokeailday.catalog.api

data class BattleRuleset(
    val version: String,
    val playerHitPoints: Int,
    val opponentHitPoints: Int,
    val minimumStrikeDamage: Int,
    val maximumStrikeDamage: Int,
)
