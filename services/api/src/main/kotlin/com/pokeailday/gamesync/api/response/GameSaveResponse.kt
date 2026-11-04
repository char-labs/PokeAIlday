package com.pokeailday.gamesync.api.response

import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import java.time.Instant

data class GameSaveResponse(
    val version: Long,
    val schemaVersion: Int,
    val state: GameSaveState,
    val updatedAt: Instant,
    val presentation: BattlePresentation? = null,
)
