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
            field("nickname", SQLDataType.VARCHAR),
        ).values(id, "trainer-$id")
        .execute()
    return id
}
