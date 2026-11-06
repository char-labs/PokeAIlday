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
        field: BattleFieldState = BattleFieldState(),
    ): MoveExecution

    fun damage(
        user: CombatantState,
        target: CombatantState,
        move: MoveDefinition,
        rules: BattleCatalogRules,
        randomPercent: Int,
        critical: Boolean,
        field: BattleFieldState = BattleFieldState(),
    ): Int

    fun endTurn(p: CombatantState): List<CombatEvent>

    /** Fighters are already ordered by effective Speed, with application-owned tie-breaking. */
    fun endRoundWeather(
        field: BattleFieldState,
        fighters: List<CombatantState>,
        reserves: CombatReserves = CombatReserves(),
    ): List<CombatEvent>
}
