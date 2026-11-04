package com.pokeailday.gamesync.application

data class RecoveryMoveOption(
    val slot: Int,
    val name: String,
    val pp: Int,
    val maxPP: Int,
    val canUse: Boolean,
    val reason: String?,
)
