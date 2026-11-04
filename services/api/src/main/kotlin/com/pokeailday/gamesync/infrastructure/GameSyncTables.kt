package com.pokeailday.gamesync.infrastructure

import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType

internal object GameSyncTables {
    val saves = table(name("game_saves"))
    val receipts = table(name("game_command_receipts"))
    val userId = field(name("user_id"), SQLDataType.UUID)
    val version = field(name("version"), SQLDataType.BIGINT)
    val schemaVersion = field(name("schema_version"), SQLDataType.INTEGER)
    val state = field(name("state"), SQLDataType.JSONB)
    val updatedAt = field(name("updated_at"), SQLDataType.INSTANT)
    val deletedAt = field(name("deleted_at"), SQLDataType.INSTANT)
    val ownerId = field(name("owner_id"), SQLDataType.UUID)
    val commandId = field(name("command_id"), SQLDataType.UUID)
    val request = field(name("request"), SQLDataType.VARCHAR)
    val response = field(name("response"), SQLDataType.JSONB)
}
