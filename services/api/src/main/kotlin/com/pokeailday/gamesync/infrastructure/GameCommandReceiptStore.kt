package com.pokeailday.gamesync.infrastructure

import org.jooq.DSLContext
import org.springframework.stereotype.Repository
import java.util.UUID

@Repository
class GameCommandReceiptStore(
    private val dsl: DSLContext,
    private val writes: GameCommandReceiptRepository,
) {
    fun find(
        owner: UUID,
        command: UUID,
    ): Pair<String, String>? {
        val row =
            dsl
                .select(GameSyncTables.request, GameSyncTables.response)
                .from(GameSyncTables.receipts)
                .where(GameSyncTables.ownerId.eq(owner).and(GameSyncTables.commandId.eq(command)))
                .fetchOne()
                ?: return null
        return row.value1()!! to row.value2()!!.data()
    }

    fun save(receipt: GameCommandReceipt) {
        writes.save(receipt)
    }
}
