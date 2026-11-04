package com.pokeailday.gamesync.api.event

import java.time.Instant
import java.util.UUID

data class GameSaveChanged(
    val eventId: UUID,
    val ownerId: UUID,
    val version: Long,
    val updatedAt: Instant,
)
