package com.pokeailday.battle.api

/** Expected direct HP loss excludes critical hits, future turns and secondary effect utility. */
data class OpponentMoveChoice(
    val slot: Int,
    val expectedDamage: Double,
    val effectiveness: Int,
    val accuracy: Int,
)
