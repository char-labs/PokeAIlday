package com.pokeailday.catalog.infrastructure.persistence.query

import com.pokeailday.catalog.api.PublishedWildCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.catalog.api.WildRules
import org.springframework.stereotype.Repository

@Repository
class JooqWildCatalog(
    private val documents: CatalogDocumentRepository,
) : WildCatalog {
    override fun active(): PublishedWildCatalog {
        val version =
            documents.activeVersion("active-wild-ruleset")
                ?: error("No active wild catalog")
        return get(version)
    }

    override fun get(version: String): PublishedWildCatalog {
        val json =
            documents.definition(version, "wild-pokemon")
                ?: error("Unknown wild catalog: $version")
        return PublishedWildCatalog(version, documents.decode(json, WildRules::class.java))
    }
}
