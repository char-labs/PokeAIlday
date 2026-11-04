package com.pokeailday.catalog.infrastructure.persistence.query

import com.pokeailday.catalog.api.BattleRuleset
import com.pokeailday.catalog.api.BattleRulesetCatalog
import org.springframework.stereotype.Repository
import tools.jackson.databind.ObjectMapper

@Repository
class JooqBattleRulesetCatalog(
    private val documents: CatalogDocumentRepository,
    private val objectMapper: ObjectMapper,
) : BattleRulesetCatalog {
    override fun get(version: String): BattleRuleset {
        val definition =
            documents.definition(version)
                ?: throw NoSuchElementException("Unknown battle ruleset: $version")
        val node = objectMapper.readTree(definition)
        return BattleRuleset(
            version = version,
            playerHitPoints = node.path("playerHitPoints").asInt(),
            opponentHitPoints = node.path("opponentHitPoints").asInt(),
            minimumStrikeDamage = node.path("minimumStrikeDamage").asInt(),
            maximumStrikeDamage = node.path("maximumStrikeDamage").asInt(),
        )
    }
}
