package com.pokeailday.gamesync.domain.activity

data class DesktopActivityDecision(
    val state: DesktopActivityState,
    val awardedXp: Int,
    val acceptedSeconds: Int = 0,
)
