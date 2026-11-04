package com.pokeailday.gamesync.api.response

import tools.jackson.databind.JsonNode
import java.util.UUID

/** Receipt metadata only. Never a client-controlled save field. */
data class BattlePresentation(
    val id: UUID,
    val player: JsonNode,
    val opponent: JsonNode,
    val events: List<BattleVisualEvent>,
)
