package com.pokeailday.gamesync.api.request

import tools.jackson.databind.JsonNode

data class SaveWriteRequest(
    val expectedVersion: Long,
    val schemaVersion: Int,
    val state: JsonNode,
)
