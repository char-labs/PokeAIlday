package com.pokeailday.catalog.infrastructure.persistence.query

import com.pokeailday.catalog.api.PublishedWildCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.catalog.api.WildRules
import org.jooq.DSLContext
import org.springframework.stereotype.Repository
import tools.jackson.databind.ObjectMapper

@Repository
class JooqWildCatalog(private val dsl: DSLContext, private val mapper: ObjectMapper) : WildCatalog {
    override fun active(): PublishedWildCatalog {
        val json = dsl.fetchOne("SELECT value::text FROM service_metadata WHERE metadata_key = 'active-wild-ruleset'")?.get(0, String::class.java)
            ?: error("No active wild catalog")
        return get(mapper.readTree(json).path("version").asText())
    }

    override fun get(version: String): PublishedWildCatalog {
        val json = dsl.fetchOne("SELECT definition::text FROM rulesets WHERE version = ? AND category = 'wild-pokemon'", version)?.get(0, String::class.java)
            ?: error("Unknown wild catalog: $version")
        return PublishedWildCatalog(version, mapper.readValue(json, WildRules::class.java))
    }
}
