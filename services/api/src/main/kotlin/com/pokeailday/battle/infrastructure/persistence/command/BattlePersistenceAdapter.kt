package com.pokeailday.battle.infrastructure.persistence.command

import com.pokeailday.battle.domain.Battle
import com.pokeailday.battle.domain.BattleRepository
import com.pokeailday.battle.infrastructure.persistence.BattleCommandReceiptTable
import com.pokeailday.battle.infrastructure.persistence.BattleEventTable
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.max
import org.springframework.stereotype.Repository
import org.springframework.transaction.annotation.Transactional
import tools.jackson.databind.ObjectMapper

@Repository
class BattlePersistenceAdapter(
    private val battles: BattleJpaRepository,
    private val dsl: DSLContext,
    private val cipher: BattleSeedCipher,
    private val objectMapper: ObjectMapper,
) : BattleRepository {
    private val events = BattleEventTable()
    private val receipts = BattleCommandReceiptTable()

    @Transactional
    override fun save(battle: Battle): Battle {
        val id = battle.snapshot().id
        val existing = battles.findById(id).orElse(null)
        if (existing == null) {
            battles.save(BattleEntity.from(battle, cipher, objectMapper))
        } else {
            existing.apply(battle, cipher, objectMapper)
        }
        appendEvents(battle)
        appendCommandReceipts(battle)
        return battle
    }

    private fun appendEvents(battle: Battle) {
        val snapshot = battle.snapshot()
        val battleId = snapshot.id
        val maximumSequence = max(events.sequence)
        val lastSequence =
            dsl
                .select(maximumSequence)
                .from(events.table)
                .where(events.battleId.eq(battleId))
                .fetchOne(maximumSequence) ?: 0L
        val inserts =
            battle
                .eventHistory()
                .asSequence()
                .filter { it.sequence > lastSequence }
                .map { event ->
                    dsl
                        .insertInto(events.table)
                        .columns(
                            events.battleId,
                            events.sequence,
                            events.eventType,
                            events.payload,
                        ).values(
                            battleId,
                            event.sequence,
                            event.javaClass.simpleName,
                            JSONB.valueOf(objectMapper.writeValueAsString(event)),
                        )
                }.toList()
        if (inserts.isNotEmpty()) dsl.batch(inserts).execute()
    }

    private fun appendCommandReceipts(battle: Battle) {
        val battleId = battle.snapshot().id
        val inserts =
            battle.commandReceipts().map { receipt ->
                dsl
                    .insertInto(receipts.table)
                    .columns(
                        receipts.battleId,
                        receipts.commandId,
                        receipts.commandType,
                        receipts.resultingStateVersion,
                        receipts.result,
                    ).values(
                        battleId,
                        receipt.commandId,
                        "SubmitBattleAction",
                        receipt.result.snapshot.stateVersion,
                        JSONB.valueOf(objectMapper.writeValueAsString(receipt.result)),
                    ).onConflict(receipts.battleId, receipts.commandId)
                    .doNothing()
            }
        if (inserts.isNotEmpty()) dsl.batch(inserts).execute()
    }
}
