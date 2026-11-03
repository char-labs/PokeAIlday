package com.pokeailday.battle.infrastructure.persistence.command

import com.pokeailday.battle.domain.Battle
import com.pokeailday.battle.domain.BattleStatus
import jakarta.persistence.CascadeType
import jakarta.persistence.Column
import jakarta.persistence.Entity
import jakarta.persistence.FetchType
import jakarta.persistence.Id
import jakarta.persistence.JoinColumn
import jakarta.persistence.ManyToOne
import jakarta.persistence.OneToMany
import jakarta.persistence.Table
import jakarta.persistence.Version
import org.hibernate.annotations.JdbcTypeCode
import org.hibernate.type.SqlTypes
import tools.jackson.databind.ObjectMapper
import java.time.Instant
import java.util.UUID

@Entity
@Table(name = "battles")
class BattleEntity(
    @Id
    var id: UUID = UUID.randomUUID(),
    @Column(name = "owner_id", nullable = false)
    var ownerId: UUID = UUID.randomUUID(),
    @Column(name = "ruleset_version", nullable = false)
    var rulesetVersion: String = "",
    @Column(name = "rng_algorithm_version", nullable = false)
    var rngAlgorithmVersion: String = RNG_ALGORITHM_VERSION,
    @Column(name = "seed_commit", nullable = false)
    var seedCommit: String = "",
    @Column(name = "seed_ciphertext", nullable = false)
    var seedCiphertext: ByteArray = byteArrayOf(),
    @Column(name = "seed_reveal")
    var seedReveal: String? = null,
    @Column(nullable = false)
    var status: String = BattleStatus.ACTIVE.name,
    @Column(name = "state_version", nullable = false)
    var stateVersion: Long = 0,
    @Column(name = "player_hit_points", nullable = false)
    var playerHitPoints: Int = 0,
    @Column(name = "opponent_hit_points", nullable = false)
    var opponentHitPoints: Int = 0,
    @JdbcTypeCode(SqlTypes.JSON)
    @Column(name = "state_snapshot", nullable = false)
    var stateSnapshot: String = "{}",
    @Column(name = "created_at", nullable = false)
    var createdAt: Instant = Instant.now(),
    @Column(name = "updated_at", nullable = false)
    var updatedAt: Instant = Instant.now(),
) {
    @Version
    @Column(nullable = false)
    var version: Long = 0

    @OneToMany(mappedBy = "battle", cascade = [CascadeType.ALL], orphanRemoval = true, fetch = FetchType.EAGER)
    val events: MutableList<BattleEventEntity> = mutableListOf()

    @OneToMany(mappedBy = "battle", cascade = [CascadeType.ALL], orphanRemoval = true, fetch = FetchType.EAGER)
    val commandReceipts: MutableList<BattleCommandReceiptEntity> = mutableListOf()

    fun apply(battle: Battle, cipher: BattleSeedCipher, objectMapper: ObjectMapper) {
        val snapshot = battle.snapshot()
        id = snapshot.id
        ownerId = snapshot.ownerId
        rulesetVersion = snapshot.rulesetVersion
        seedCommit = snapshot.seedCommit
        seedCiphertext = cipher.encrypt(battle.seedForPersistence())
        seedReveal = snapshot.seedReveal
        status = snapshot.status.name
        stateVersion = snapshot.stateVersion
        playerHitPoints = snapshot.playerHitPoints
        opponentHitPoints = snapshot.opponentHitPoints
        stateSnapshot = objectMapper.writeValueAsString(snapshot)
        updatedAt = Instant.now()

        val storedSequences = events.mapTo(mutableSetOf()) { it.sequence }
        battle.eventHistory().filterNot { it.sequence in storedSequences }.forEach { event ->
            events += BattleEventEntity(battle = this, sequence = event.sequence, eventType = event.javaClass.simpleName, payload = objectMapper.writeValueAsString(event))
        }
        val storedCommandIds = commandReceipts.mapTo(mutableSetOf()) { it.commandId }
        battle.commandReceipts().filterNot { it.commandId in storedCommandIds }.forEach { receipt ->
            commandReceipts += BattleCommandReceiptEntity(
                battle = this,
                commandId = receipt.commandId,
                commandType = "SubmitBattleAction",
                resultingStateVersion = receipt.result.snapshot.stateVersion,
                result = objectMapper.writeValueAsString(receipt.result),
            )
        }
    }

    companion object {
        const val RNG_ALGORITHM_VERSION = "sha256-purpose-v1"

        fun from(battle: Battle, cipher: BattleSeedCipher, objectMapper: ObjectMapper): BattleEntity =
            BattleEntity().also { entity ->
                entity.apply(battle, cipher, objectMapper)
            }
    }
}

@Entity
@Table(name = "battle_events")
class BattleEventEntity(
    @Id
    @jakarta.persistence.GeneratedValue(strategy = jakarta.persistence.GenerationType.IDENTITY)
    var id: Long? = null,
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "battle_id", nullable = false)
    var battle: BattleEntity? = null,
    @Column(nullable = false)
    var sequence: Long = 0,
    @Column(name = "event_type", nullable = false)
    var eventType: String = "",
    @JdbcTypeCode(SqlTypes.JSON)
    @Column(nullable = false)
    var payload: String = "{}",
)

@Entity
@Table(name = "battle_command_receipts")
class BattleCommandReceiptEntity(
    @Id
    @jakarta.persistence.GeneratedValue(strategy = jakarta.persistence.GenerationType.IDENTITY)
    var id: Long? = null,
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "battle_id", nullable = false)
    var battle: BattleEntity? = null,
    @Column(name = "command_id", nullable = false)
    var commandId: UUID = UUID.randomUUID(),
    @Column(name = "command_type", nullable = false)
    var commandType: String = "",
    @Column(name = "resulting_state_version", nullable = false)
    var resultingStateVersion: Long = 0,
    @JdbcTypeCode(SqlTypes.JSON)
    @Column(nullable = false)
    var result: String = "{}",
)
