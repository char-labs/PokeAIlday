package com.pokeaildaytests.support

import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import java.util.UUID

fun DSLContext.seedAccount(id: UUID = UUID.randomUUID()): UUID {
    insertInto(table("app_users"))
        .columns(
            field("id", SQLDataType.UUID),
            field("provider_subject", SQLDataType.VARCHAR),
            field("nickname", SQLDataType.VARCHAR),
        ).values(id, id.mostSignificantBits.toString(), "trainer-$id")
        .execute()
    return id
}
