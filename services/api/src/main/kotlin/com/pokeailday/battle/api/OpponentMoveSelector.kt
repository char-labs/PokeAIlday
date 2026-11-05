package com.pokeailday.battle.api
import com.pokeailday.catalog.api.BattleCatalogRules
import java.util.random.RandomGenerator

interface OpponentMoveSelector {
    fun select(
        user: CombatantState,
        target: CombatantState,
        options: List<OpponentMoveOption>,
        rules: BattleCatalogRules,
        rng: RandomGenerator,
        field: BattleFieldState = BattleFieldState(),
    ): OpponentMoveChoice?
}
