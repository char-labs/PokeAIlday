package com.pokeailday.battle.infrastructure.persistence.query

import com.pokeailday.battle.api.BattleDetailView
import com.pokeailday.battle.api.BattleEventView
import com.pokeailday.battle.api.BattleQueryService
import com.pokeailday.battle.infrastructure.persistence.BattleEventTable
import com.pokeailday.battle.infrastructure.persistence.BattleTable
import org.jooq.DSLContext
import org.springframework.stereotype.Repository
import tools.jackson.databind.ObjectMapper
import java.util.UUID

@Repository
class JooqBattleQueryService(
    private val dsl: DSLContext,
    private val objectMapper: ObjectMapper,
) : BattleQueryService {
    private val battle = BattleTable("b")
    private val event = BattleEventTable("e")

    override fun getBattle(
        ownerId: UUID,
        battleId: UUID,
    ): BattleDetailView? {
        val rows =
            dsl
                .select(
                    battle.id,
                    battle.status,
                    battle.stateVersion,
                    battle.stateSnapshot,
                    event.sequence,
                    event.eventType,
                    event.payload,
                    event.occurredAt,
                ).from(battle.table)
                .join(event.table)
                .on(event.battleId.eq(battle.id))
                .where(
                    battle.id
                        .eq(battleId)
                        .and(battle.ownerId.eq(ownerId))
                        .and(battle.deletedAt.isNull),
                ).orderBy(event.sequence.asc())
                .fetch()

        val first = rows.firstOrNull() ?: return null
        return BattleDetailView(
            id = first.get(battle.id)!!,
            status = first.get(battle.status)!!,
            stateVersion = first.get(battle.stateVersion)!!,
            snapshot = objectMapper.readTree(first.get(battle.stateSnapshot)!!.data()),
            events =
                rows.map { row ->
                    BattleEventView(
                        sequence = row.get(event.sequence)!!,
                        type = row.get(event.eventType)!!,
                        payload = objectMapper.readTree(row.get(event.payload)!!.data()),
                        occurredAt = row.get(event.occurredAt)!!,
                    )
                },
        )
    }
}
