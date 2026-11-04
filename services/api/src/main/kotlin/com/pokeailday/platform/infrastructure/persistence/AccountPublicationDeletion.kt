package com.pokeailday.platform.infrastructure.persistence

import com.pokeailday.identity.AccountDeleting
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.springframework.context.event.EventListener
import org.springframework.stereotype.Component

@Component
class AccountPublicationDeletion(
    private val dsl: DSLContext,
) {
    @EventListener
    fun delete(event: AccountDeleting) {
        dsl
            .deleteFrom(table("event_publication"))
            .where(field("(serialized_event::jsonb ->> 'ownerId')", SQLDataType.VARCHAR).eq(event.userId.toString()))
            .execute()
    }
}
