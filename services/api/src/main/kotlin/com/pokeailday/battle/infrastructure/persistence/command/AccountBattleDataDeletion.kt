package com.pokeailday.battle.infrastructure.persistence.command

import com.pokeailday.identity.AccountDeleting
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.springframework.context.event.EventListener
import org.springframework.stereotype.Component

@Component
class AccountBattleDataDeletion(
    private val dsl: DSLContext,
) {
    @EventListener
    fun delete(event: AccountDeleting) {
        val battles =
            dsl
                .select(field("id", SQLDataType.UUID))
                .from(table("battles"))
                .where(field("owner_id", SQLDataType.UUID).eq(event.userId))
        for (name in listOf("battle_events", "battle_command_receipts")) {
            dsl.deleteFrom(table(name)).where(field("battle_id", SQLDataType.UUID).`in`(battles)).execute()
        }
        dsl.deleteFrom(table("battles")).where(field("owner_id", SQLDataType.UUID).eq(event.userId)).execute()
    }
}
