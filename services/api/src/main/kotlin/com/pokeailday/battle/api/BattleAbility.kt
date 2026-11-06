package com.pokeailday.battle.api
import com.pokeailday.catalog.api.AbilityEffect

data class BattleAbility(
    val id: Int,
    val displayName: String,
    val effect: AbilityEffect,
)
