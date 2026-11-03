package com.pokeailday.catalog.infrastructure.persistence.query

import com.pokeailday.catalog.api.BattleRulesetCatalog
import com.pokeailday.catalog.api.BattleRuleset
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.springframework.stereotype.Repository
import tools.jackson.databind.ObjectMapper

@Repository
class JooqBattleRulesetCatalog(
    private val dsl: DSLContext,
    private val objectMapper: ObjectMapper,
) : BattleRulesetCatalog {
    override fun get(version: String): BattleRuleset {
        val definition = dsl.select(field(name("definition"), JSONB::class.java))
            .from(table(name("rulesets")))
            .where(field(name("version"), String::class.java).eq(version))
            .fetchOne(0, JSONB::class.java)
            ?.data()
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
