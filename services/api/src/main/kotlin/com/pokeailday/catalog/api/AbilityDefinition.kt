package com.pokeailday.catalog.api

data class AbilityDefinition(
    val id: Int,
    val identifier: String,
    val displayName: String,
    val effect: AbilityEffect,
    val supported: Boolean = effect != AbilityEffect.UNSUPPORTED,
)
