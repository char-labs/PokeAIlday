package com.pokeailday.battle.api
import com.pokeailday.catalog.api.BattleCatalogRules

object BattleAbilities {
    /** Empty v1/v2 catalogs intentionally activate no traits, including newly backfilled descriptors. */
    fun resolve(
        id: Int?,
        rules: BattleCatalogRules,
    ): BattleAbility? =
        id?.let { value ->
            rules.abilities.firstOrNull { it.id == value }?.let { BattleAbility(it.id, it.displayName, it.effect) }
        }
}
