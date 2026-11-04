package com.pokeailday.battle.infrastructure.persistence

import org.jooq.DataType
import org.jooq.Field
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table

internal abstract class BattleSqlTable(
    tableName: String,
    alias: String?,
) {
    private val qualifier = alias ?: tableName
    val table = table(name(tableName)).let { if (alias == null) it else it.`as`(alias) }

    protected fun <T> column(
        columnName: String,
        type: DataType<T>,
    ): Field<T> = field(name(qualifier, columnName), type)
}
