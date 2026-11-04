package com.pokeailday.battle.api

import com.pokeailday.catalog.api.BattleCatalogRules
import com.pokeailday.catalog.api.MoveDefinition
import java.util.random.RandomGenerator

interface HgssCombatEngine {
    fun goesFirst(
        a: CombatantState,
        moveA: MoveDefinition,
        b: CombatantState,
        moveB: MoveDefinition,
        rng: RandomGenerator,
    ): Boolean

    fun execute(
        user: CombatantState,
        target: CombatantState,
        move: MoveDefinition,
        rules: BattleCatalogRules,
        rng: RandomGenerator,
    ): MoveExecution

    fun damage(
        user: CombatantState,
        target: CombatantState,
        move: MoveDefinition,
        rules: BattleCatalogRules,
        randomPercent: Int,
        critical: Boolean,
    ): Int

    fun endTurn(p: CombatantState): List<CombatEvent>
}
