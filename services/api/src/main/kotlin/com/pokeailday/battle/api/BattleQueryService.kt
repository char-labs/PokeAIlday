package com.pokeailday.battle.api

import tools.jackson.databind.JsonNode
import java.time.Instant
import java.util.UUID

data class BattleEventView(val sequence: Long, val type: String, val payload: JsonNode, val occurredAt: Instant)

data class BattleDetailView(
    val id: UUID,
    val status: String,
    val stateVersion: Long,
    val snapshot: JsonNode,
    val events: List<BattleEventView>,
)

interface BattleQueryService {
    fun getBattle(ownerId: UUID, battleId: UUID): BattleDetailView?
}
