package com.pokeailday.battle.domain

import java.util.UUID

data class BattleSnapshot(
    val id: UUID,
    val ownerId: UUID,
    val rulesetVersion: String,
    val seedCommit: String,
    val status: BattleStatus,
    val stateVersion: Long,
    val playerHitPoints: Int,
    val opponentHitPoints: Int,
    val seedReveal: String?,
)
