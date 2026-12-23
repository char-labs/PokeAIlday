package com.pokeailday.gamesync.api.response

import com.pokeailday.gamesync.domain.snapshot.CloudState
import java.time.Instant

data class CloudSaveResponse(
    val version: Long,
    val schemaVersion: Int,
    val state: CloudState,
    val updatedAt: Instant,
)
