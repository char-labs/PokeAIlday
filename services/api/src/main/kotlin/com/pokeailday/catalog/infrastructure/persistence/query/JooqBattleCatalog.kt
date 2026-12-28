package com.pokeailday.catalog.infrastructure.persistence.query

import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.BattleCatalogRules
import com.pokeailday.catalog.api.PublishedBattleCatalog
import org.springframework.stereotype.Repository
import java.util.concurrent.ConcurrentHashMap

@Repository
class JooqBattleCatalog(
    private val documents: CatalogDocumentRepository,
) : BattleCatalog {
    // Immutable definitions may be cached; always re-read the publication pointer.
    private val definitions = ConcurrentHashMap<String, PublishedBattleCatalog>()

    override fun active(): PublishedBattleCatalog {
        val version =
            documents.activeVersion("active-battle-ruleset")
                ?: error("No active battle catalog")
        return get(version)
    }

    override fun get(version: String): PublishedBattleCatalog =
        definitions.computeIfAbsent(version) {
            val json =
                if (version == BattleCatalog.CLOUD_VERSION) {
                    // Never replace this resource: persisted matches resume with the version pinned at acceptance.
                    requireNotNull(javaClass.getResource("/catalog/$version.json")).readText()
                } else {
                    documents.definition(version, "battle-policy") ?: error("Unknown battle catalog: $version")
                }
            PublishedBattleCatalog(version, documents.decode(json, BattleCatalogRules::class.java))
        }
}
