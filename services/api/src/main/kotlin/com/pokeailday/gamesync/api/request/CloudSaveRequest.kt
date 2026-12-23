package com.pokeailday.gamesync.api.request

import com.pokeailday.gamesync.domain.snapshot.CloudState

data class CloudSaveRequest(
    val expectedVersion: Long,
    val schemaVersion: Int,
    val state: CloudState,
)
