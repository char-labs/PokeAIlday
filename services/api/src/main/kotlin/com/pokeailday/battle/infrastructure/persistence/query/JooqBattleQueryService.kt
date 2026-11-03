package com.pokeailday.battle.infrastructure.persistence.query

import com.pokeailday.battle.api.BattleDetailView
import com.pokeailday.battle.api.BattleEventView
import com.pokeailday.battle.api.BattleQueryService
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.springframework.stereotype.Repository
import tools.jackson.databind.ObjectMapper
import java.time.OffsetDateTime
import java.util.UUID

@Repository
class JooqBattleQueryService(
    private val dsl: DSLContext,
    private val objectMapper: ObjectMapper,
) : BattleQueryService {
    override fun getBattle(ownerId: UUID, battleId: UUID): BattleDetailView? {
        val battle = table(name("battles")).`as`("b")
        val event = table(name("battle_events")).`as`("e")
        val rows = dsl.select(
            field(name("b", "id"), UUID::class.java),
            field(name("b", "status"), String::class.java),
            field(name("b", "state_version"), Long::class.java),
            field(name("b", "state_snapshot"), JSONB::class.java),
            field(name("e", "sequence"), Long::class.java),
            field(name("e", "event_type"), String::class.java),
            field(name("e", "payload"), JSONB::class.java),
            field(name("e", "occurred_at"), OffsetDateTime::class.java),
        )
            .from(battle)
            .join(event).on(field(name("e", "battle_id"), UUID::class.java).eq(field(name("b", "id"), UUID::class.java)))
            .where(
                field(name("b", "id"), UUID::class.java).eq(battleId)
                    .and(field(name("b", "owner_id"), UUID::class.java).eq(ownerId))
                    .and(field(name("b", "deleted_at"), OffsetDateTime::class.java).isNull),
            )
            .orderBy(field(name("e", "sequence"), Long::class.java).asc())
            .fetch()

        val first = rows.firstOrNull() ?: return null
        return BattleDetailView(
            id = first.get(field(name("b", "id"), UUID::class.java))!!,
            status = first.get(field(name("b", "status"), String::class.java))!!,
            stateVersion = first.get(field(name("b", "state_version"), Long::class.java))!!,
            snapshot = objectMapper.readTree(first.get(field(name("b", "state_snapshot"), JSONB::class.java))!!.data()),
            events = rows.map { row ->
                BattleEventView(
                    sequence = row.get(field(name("e", "sequence"), Long::class.java))!!,
                    type = row.get(field(name("e", "event_type"), String::class.java))!!,
                    payload = objectMapper.readTree(row.get(field(name("e", "payload"), JSONB::class.java))!!.data()),
                    occurredAt = row.get(field(name("e", "occurred_at"), OffsetDateTime::class.java))!!.toInstant(),
                )
            },
        )
    }
}
