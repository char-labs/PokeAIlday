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

data class BattleCommandResult(
    val snapshot: BattleSnapshot,
    val events: List<BattleEvent>,
    val replayed: Boolean,
)

data class BattleCommandReceipt(
    val commandId: UUID,
    val result: BattleCommandResult,
)

class Battle private constructor(
    private val id: UUID,
    private val ownerId: UUID,
    private val rules: BattleRules,
    private val seed: BattleSeed,
) {
    private val events = mutableListOf<BattleEvent>()
    private val processedCommands = mutableMapOf<UUID, BattleCommandResult>()
    private var status = BattleStatus.ACTIVE
    private var stateVersion = 0L
    private var playerHitPoints = rules.playerHitPoints
    private var opponentHitPoints = rules.opponentHitPoints
    private var turn = 1L
    private var seedReveal: String? = null

    init {
        record { sequence -> BattleEvent.BattleCreated(sequence, rules.version) }
        record { sequence -> BattleEvent.BattleSeedCommitted(sequence, seed.commit) }
        record { sequence -> BattleEvent.TurnStarted(sequence, turn, Combatant.PLAYER) }
    }

    fun submit(
        action: BattleAction,
        commandId: UUID,
        expectedStateVersion: Long,
    ): BattleCommandResult {
        processedCommands[commandId]?.let { return it.copy(replayed = true) }
        if (expectedStateVersion != stateVersion) throw StaleBattleVersion(expectedStateVersion, stateVersion)
        check(status == BattleStatus.ACTIVE) { "Battle is already $status" }

        val firstSequence = nextSequence()
        resolveStrike(Combatant.PLAYER, Combatant.OPPONENT, action, "player:$turn")
        if (status == BattleStatus.ACTIVE) {
            resolveStrike(Combatant.OPPONENT, Combatant.PLAYER, action, "opponent:$turn")
        }
        if (status == BattleStatus.ACTIVE) {
            turn += 1
            record { sequence -> BattleEvent.TurnStarted(sequence, turn, Combatant.PLAYER) }
        }
        stateVersion += 1

        val result = BattleCommandResult(
            snapshot = snapshot(),
            events = events.filter { it.sequence >= firstSequence },
            replayed = false,
        )
        processedCommands[commandId] = result
        return result
    }

    fun snapshot() = BattleSnapshot(
        id = id,
        ownerId = ownerId,
        rulesetVersion = rules.version,
        seedCommit = seed.commit,
        status = status,
        stateVersion = stateVersion,
        playerHitPoints = playerHitPoints,
        opponentHitPoints = opponentHitPoints,
        seedReveal = seedReveal,
    )

    fun eventHistory(): List<BattleEvent> = events.toList()

    fun commandReceipts(): List<BattleCommandReceipt> = processedCommands.map { (commandId, result) ->
        BattleCommandReceipt(commandId, result)
    }

    internal fun seedForPersistence(): BattleSeed = seed

    private fun resolveStrike(
        actor: Combatant,
        target: Combatant,
        action: BattleAction,
        purpose: String,
    ) {
        record { sequence -> BattleEvent.BattleActionAccepted(sequence, actor, action) }
        val damage = seed.roll(purpose, rules.minimumStrikeDamage, rules.maximumStrikeDamage)
        if (target == Combatant.OPPONENT) opponentHitPoints = (opponentHitPoints - damage).coerceAtLeast(0)
        else playerHitPoints = (playerHitPoints - damage).coerceAtLeast(0)
        val remaining = if (target == Combatant.OPPONENT) opponentHitPoints else playerHitPoints
        record { sequence -> BattleEvent.StrikeResolved(sequence, actor, target, damage, remaining) }

        when {
            opponentHitPoints == 0 -> finish(BattleStatus.WON)
            playerHitPoints == 0 -> finish(BattleStatus.LOST)
        }
    }

    private fun finish(result: BattleStatus) {
        status = result
        seedReveal = seed.reveal()
        record { sequence -> BattleEvent.BattleFinished(sequence, status) }
        record { sequence -> BattleEvent.BattleSeedRevealed(sequence, seedReveal!!) }
    }

    private fun record(create: (Long) -> BattleEvent) {
        events += create(nextSequence())
    }

    private fun nextSequence(): Long = events.size.toLong() + 1

    companion object {
        fun start(
            id: UUID,
            ownerId: UUID,
            rules: BattleRules,
            seed: BattleSeed,
        ): Battle = Battle(id, ownerId, rules, seed)
    }
}
