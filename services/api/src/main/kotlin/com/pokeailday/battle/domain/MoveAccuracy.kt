package com.pokeailday.battle.domain

internal data class MoveAccuracy(
    val percent: Int,
    val requiresRoll: Boolean,
)
