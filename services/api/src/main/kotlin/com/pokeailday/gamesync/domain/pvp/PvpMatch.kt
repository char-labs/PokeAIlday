package com.pokeailday.gamesync.domain.pvp

import com.pokeailday.battle.api.BattleFieldState
import com.pokeailday.battle.api.CombatEvent
import java.time.Instant
import java.util.UUID

data class PvpMatch(
    val id: UUID,
    val participants: List<PvpParticipant>,
    val seed: String,
    val seedCommit: String,
    val rulesVersion: String,
    val itemVersion: String,
    var turn: Int = 1,
    var version: Long = 1,
    var status: String = "ACTIVE",
    var deadline: Instant,
    var winner: UUID? = null,
    var failureCode: String? = null,
    var field: BattleFieldState = BattleFieldState(),
    val commands: MutableList<PvpCommand> = mutableListOf(),
    val casual: Boolean = false,
    val events: MutableList<CombatEvent> = mutableListOf(),
) {
    fun participant(owner: UUID): PvpParticipant = participants.first { it.owner == owner }

    fun choices(): List<PvpCommand> = commands.filter { it.request.turn == turn }

    fun ready(now: Instant): Boolean = status == "ACTIVE" && (choices().size == 2 || !now.isBefore(deadline))
}
