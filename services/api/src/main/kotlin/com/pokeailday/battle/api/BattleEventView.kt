package com.pokeailday.battle.api

import tools.jackson.databind.JsonNode
import java.time.Instant

data class BattleEventView(
    val sequence: Long,
    val type: String,
    val payload: JsonNode,
    val occurredAt: Instant,
)
