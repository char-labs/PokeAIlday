package com.pokeailday.gamesync.infrastructure.pvp

import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType

object PvpTable {
    val matches = table("pvp_matches")
    val id = field("id", SQLDataType.UUID)
    val first = field("first_owner", SQLDataType.UUID)
    val second = field("second_owner", SQLDataType.UUID)
    val status = field("status", SQLDataType.VARCHAR)
    val state = field("state", SQLDataType.JSONB)
    val updatedAt = field("updated_at", SQLDataType.INSTANT)
    val checkAt = field("next_check_at", SQLDataType.INSTANT)
}
