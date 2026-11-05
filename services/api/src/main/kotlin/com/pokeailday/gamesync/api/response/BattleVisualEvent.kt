package com.pokeailday.gamesync.api.response

data class BattleVisualEvent(
    val kind: String,
    val side: String,
    val hpBefore: Int,
    val hpAfter: Int,
    val maxHP: Int,
    val move: String? = null,
    val shakes: Int? = null,
    val caught: Boolean? = null,
    val message: String? = null,
    val effectiveness: Int? = null,
    val critical: Boolean? = null,
    val missed: Boolean? = null,
    val stat: String? = null,
    val stages: Int? = null,
    val weather: String? = null,
    val weatherTurns: Int? = null,
)
