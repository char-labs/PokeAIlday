package com.pokeailday.battle.domain

sealed interface BattleEvent {
    val sequence: Long

    data class BattleCreated(
        override val sequence: Long,
        val rulesetVersion: String,
    ) : BattleEvent

    data class BattleSeedCommitted(
        override val sequence: Long,
        val seedCommit: String,
    ) : BattleEvent

    data class TurnStarted(
        override val sequence: Long,
        val turn: Long,
        val owner: Combatant,
    ) : BattleEvent

    data class BattleActionAccepted(
        override val sequence: Long,
        val actor: Combatant,
        val action: BattleAction,
    ) : BattleEvent

    data class StrikeResolved(
        override val sequence: Long,
        val actor: Combatant,
        val target: Combatant,
        val damage: Int,
        val remainingHitPoints: Int,
    ) : BattleEvent

    data class BattleFinished(
        override val sequence: Long,
        val status: BattleStatus,
    ) : BattleEvent

    data class BattleSeedRevealed(
        override val sequence: Long,
        val seed: String,
    ) : BattleEvent
}
