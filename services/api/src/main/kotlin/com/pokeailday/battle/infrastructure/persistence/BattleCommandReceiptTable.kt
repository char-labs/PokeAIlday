package com.pokeailday.battle.infrastructure.persistence

import org.jooq.impl.SQLDataType

internal class BattleCommandReceiptTable(
    alias: String? = null,
) : BattleSqlTable("battle_command_receipts", alias) {
    val battleId = column("battle_id", SQLDataType.UUID)
    val commandId = column("command_id", SQLDataType.UUID)
    val commandType = column("command_type", SQLDataType.VARCHAR)
    val resultingStateVersion = column("resulting_state_version", SQLDataType.BIGINT)
    val result = column("result", SQLDataType.JSONB)
}
