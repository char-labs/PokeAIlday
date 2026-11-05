package com.pokeailday.battle.domain

import com.pokeailday.catalog.api.BattleCatalogRules
import tools.jackson.databind.json.JsonMapper
import tools.jackson.module.kotlin.KotlinModule

internal object BattleRuleFixture {
    val rules: BattleCatalogRules =
        run {
            val sql =
                requireNotNull(
                    javaClass.getResourceAsStream("/migrations/V6__hgss_battle_catalog.sql"),
                ).bufferedReader().use { it.readText() }
            val json = sql.substringAfter("'battle-policy', '").substringBefore("'::jsonb").replace("''", "'")
            val mapper = JsonMapper.builder().addModule(KotlinModule.Builder().build()).build()
            val original = mapper.readValue(json, BattleCatalogRules::class.java)
            original.copy(
                moves =
                    original.moves.map {
                        if (it.id in setOf(201, 240, 241, 258)) it.copy(handler = "weather", supported = true) else it
                    },
            )
        }
}
