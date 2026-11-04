package com.pokeailday.catalog.infrastructure.persistence.query

import org.jooq.DSLContext
import org.springframework.stereotype.Repository
import tools.jackson.databind.ObjectMapper

@Repository
class CatalogDocumentRepository(
    private val dsl: DSLContext,
    private val mapper: ObjectMapper,
) {
    fun activeVersion(pointer: String): String? =
        dsl
            .select(CatalogTables.metadataValue)
            .from(CatalogTables.metadata)
            .where(CatalogTables.metadataKey.eq(pointer))
            .fetchOne(CatalogTables.metadataValue)
            ?.data()
            ?.let { mapper.readTree(it).path("version").asString() }

    fun definition(
        version: String,
        category: String? = null,
    ): String? {
        val condition = CatalogTables.version.eq(version)
        return dsl
            .select(CatalogTables.definition)
            .from(CatalogTables.rulesets)
            .where(if (category == null) condition else condition.and(CatalogTables.category.eq(category)))
            .fetchOne(CatalogTables.definition)
            ?.data()
    }

    fun <T : Any> decode(
        json: String,
        type: Class<T>,
    ): T = mapper.readValue(json, type)
}
