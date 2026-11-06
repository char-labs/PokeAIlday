package com.pokeailday.battle.api

data class CombatEvent(
    val kind: String,
    val side: String,
    val hpBefore: Int,
    val hpAfter: Int,
    val maxHP: Int,
    val move: String? = null,
    val message: String? = null,
    val effectiveness: Int? = null,
    val critical: Boolean? = null,
    val missed: Boolean? = null,
    val stat: String? = null,
    val stages: Int? = null,
    val weather: String? = null,
    val weatherTurns: Int? = null,
    val abilityId: Int? = null,
    val abilityName: String? = null,
    val abilityAction: AbilityActivation? = null,
)
