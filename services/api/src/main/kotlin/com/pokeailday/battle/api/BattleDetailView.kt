package com.pokeailday.battle.api

import tools.jackson.databind.JsonNode
import java.util.UUID

data class BattleDetailView(
    val id: UUID,
    val status: String,
    val stateVersion: Long,
    val snapshot: JsonNode,
    val events: List<BattleEventView>,
)
