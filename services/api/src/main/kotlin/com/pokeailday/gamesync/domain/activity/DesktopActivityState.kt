package com.pokeailday.gamesync.domain.activity
import java.time.Instant
import java.time.LocalDate
import java.util.UUID

data class DesktopActivityState(
    val day: LocalDate,
    val xp: Int = 0,
    val seconds: Int = 0,
    val lastAt: Instant? = null,
    val device: UUID? = null,
    val lastCliAt: Instant? = null,
)
