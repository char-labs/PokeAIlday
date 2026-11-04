package com.pokeailday.battle.infrastructure.persistence

import org.jooq.impl.SQLDataType

internal class BattleEventTable(
    alias: String? = null,
) : BattleSqlTable("battle_events", alias) {
    val battleId = column("battle_id", SQLDataType.UUID)
    val sequence = column("sequence", SQLDataType.BIGINT)
    val eventType = column("event_type", SQLDataType.VARCHAR)
    val payload = column("payload", SQLDataType.JSONB)
    val occurredAt = column("occurred_at", SQLDataType.INSTANT)
}
