package com.pokeailday.gamesync.api.response

import com.pokeailday.battle.api.CombatEvent
import java.time.Instant
import java.util.UUID

data class PvpBattleResponse(
    val id: UUID,
    val turn: Int,
    val version: Long,
    val status: String,
    val deadline: Instant,
    val winner: UUID?,
    val seedCommit: String,
    val failureCode: String?,
    val participants: List<PvpParticipantResponse>,
    val events: List<CombatEvent>,
    val eventCursor: Int,
    val inventory: PvpInventoryResponse,
    val seedReveal: String?,
)
