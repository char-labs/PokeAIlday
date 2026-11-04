package com.pokeailday.battle.infrastructure.persistence

import org.jooq.impl.SQLDataType

internal class BattleTable(
    alias: String? = null,
) : BattleSqlTable("battles", alias) {
    val id = column("id", SQLDataType.UUID)
    val ownerId = column("owner_id", SQLDataType.UUID)
    val status = column("status", SQLDataType.VARCHAR)
    val stateVersion = column("state_version", SQLDataType.BIGINT)
    val stateSnapshot = column("state_snapshot", SQLDataType.JSONB)
    val deletedAt = column("deleted_at", SQLDataType.INSTANT)
}
