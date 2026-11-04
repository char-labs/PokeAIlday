package com.pokeailday.gamesync.application

data class RecoveryTargetOption(
    val pokemonId: String,
    val canUse: Boolean,
    val reason: String?,
    val moves: List<RecoveryMoveOption>,
)
