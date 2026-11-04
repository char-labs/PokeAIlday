package com.pokeailday.gamesync

import tools.jackson.databind.JsonNode
import java.util.UUID

/** Receipt metadata only. Never a client-controlled save field. */
data class BattlePresentation(val id: UUID, val player: JsonNode, val opponent: JsonNode, val events: List<BattleVisualEvent>)
data class BattleVisualEvent(val kind: String, val side: String, val hpBefore: Int, val hpAfter: Int,
                            val maxHP: Int, val move: String? = null, val shakes: Int? = null, val caught: Boolean? = null)
