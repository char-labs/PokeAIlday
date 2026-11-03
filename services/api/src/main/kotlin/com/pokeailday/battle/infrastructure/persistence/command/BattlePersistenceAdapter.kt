package com.pokeailday.battle.infrastructure.persistence.command

import com.pokeailday.battle.domain.Battle
import com.pokeailday.battle.domain.BattleRepository
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.springframework.stereotype.Repository
import org.springframework.transaction.annotation.Transactional
import tools.jackson.databind.ObjectMapper
import java.util.UUID

@Repository
class BattlePersistenceAdapter(
    private val battles: BattleJpaRepository,
    private val dsl: DSLContext,
    private val cipher: BattleSeedCipher,
    private val objectMapper: ObjectMapper,
) : BattleRepository {
    @Transactional
    override fun save(battle: Battle): Battle {
        val id = battle.snapshot().id
        val existing = battles.findById(id).orElse(null)
        if (existing == null) {
            battles.save(BattleEntity.from(battle, cipher, objectMapper))
        } else {
            existing.apply(battle, cipher, objectMapper)
        }
        appendEvents(battle, objectMapper)
        appendCommandReceipts(battle, objectMapper)
        return battle
    }

    private fun appendEvents(battle: Battle, objectMapper: ObjectMapper) {
        val snapshot = battle.snapshot()
        val battleId = snapshot.id
        val lastSequence = dsl.select(org.jooq.impl.DSL.max(field(name("sequence"), Long::class.java)))
            .from(table(name("battle_events")))
            .where(field(name("battle_id"), UUID::class.java).eq(battleId))
            .fetchOne(0, Long::class.java) ?: 0L
        val inserts = battle.eventHistory().asSequence()
            .filter { it.sequence > lastSequence }
            .map { event ->
                dsl.insertInto(table(name("battle_events")))
                    .columns(
                        field(name("battle_id")), field(name("sequence")),
                        field(name("event_type")), field(name("payload")),
                    )
                    .values(
                        battleId, event.sequence, event.javaClass.simpleName,
                        JSONB.valueOf(objectMapper.writeValueAsString(event)),
                    )
            }
            .toList()
        if (inserts.isNotEmpty()) dsl.batch(inserts).execute()
    }

    private fun appendCommandReceipts(battle: Battle, objectMapper: ObjectMapper) {
        val battleId = battle.snapshot().id
        val inserts = battle.commandReceipts().map { receipt ->
            dsl.insertInto(table(name("battle_command_receipts")))
                .columns(
                    field(name("battle_id")), field(name("command_id")), field(name("command_type")),
                    field(name("resulting_state_version")), field(name("result")),
                )
                .values(
                    battleId, receipt.commandId, "SubmitBattleAction",
                    receipt.result.snapshot.stateVersion,
                    JSONB.valueOf(objectMapper.writeValueAsString(receipt.result)),
                )
                .onConflict(field(name("battle_id")), field(name("command_id"))).doNothing()
        }
        if (inserts.isNotEmpty()) dsl.batch(inserts).execute()
    }
}
