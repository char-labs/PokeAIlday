package com.pokeailday.catalog.infrastructure.persistence.query

import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType

internal object CatalogTables {
    val metadata = table(name("service_metadata"))
    val metadataKey = field(name("metadata_key"), SQLDataType.VARCHAR)
    val metadataValue = field(name("value"), SQLDataType.JSONB)
    val rulesets = table(name("rulesets"))
    val version = field(name("version"), SQLDataType.VARCHAR)
    val category = field(name("category"), SQLDataType.VARCHAR)
    val definition = field(name("definition"), SQLDataType.JSONB)
}
