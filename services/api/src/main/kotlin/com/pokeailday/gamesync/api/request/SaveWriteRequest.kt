package com.pokeailday.gamesync.api.request

import com.pokeailday.gamesync.domain.snapshot.GameSaveState

data class SaveWriteRequest(
    val expectedVersion: Long,
    val schemaVersion: Int,
    val state: GameSaveState,
)
