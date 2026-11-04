package com.pokeailday.catalog.api

interface BattleRulesetCatalog {
    fun get(version: String): BattleRuleset
}
