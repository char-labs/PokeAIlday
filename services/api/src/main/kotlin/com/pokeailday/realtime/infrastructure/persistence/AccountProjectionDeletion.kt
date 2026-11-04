package com.pokeailday.realtime.infrastructure.persistence

import com.pokeailday.identity.AccountDeleting
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.springframework.context.event.EventListener
import org.springframework.stereotype.Component

@Component
class AccountProjectionDeletion(
    private val dsl: DSLContext,
) {
    @EventListener
    fun delete(event: AccountDeleting) {
        dsl
            .deleteFrom(table("realtime_save_versions"))
            .where(field("owner_id", SQLDataType.UUID).eq(event.userId))
            .execute()
    }
}
