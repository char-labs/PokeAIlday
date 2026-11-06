package com.pokeailday.gamesync.infrastructure

import com.pokeailday.identity.AccountDeleting
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.springframework.context.event.EventListener
import org.springframework.stereotype.Component

@Component
class AccountGameDataDeletion(
    private val dsl: DSLContext,
    private val saves: GameSaveRepository,
    private val activity: ActivityRangeRepository,
    private val desktop: DesktopActivityRepository,
) {
    @EventListener
    fun delete(event: AccountDeleting) {
        saves.lock(event.userId)
        activity.deleteOwner(event.userId)
        desktop.deleteOwner(event.userId)
        dsl
            .deleteFrom(table("game_command_receipts"))
            .where(field("owner_id", SQLDataType.UUID).eq(event.userId))
            .execute()
        dsl
            .deleteFrom(table("game_saves"))
            .where(field("user_id", SQLDataType.UUID).eq(event.userId))
            .execute()
    }
}
