package com.pokeailday.gamesync.api.response

import tools.jackson.databind.JsonNode
import java.time.Instant

data class GameSaveResponse(
    val version: Long,
    val schemaVersion: Int,
    val state: JsonNode,
    val updatedAt: Instant,
    val presentation: BattlePresentation? = null,
)
