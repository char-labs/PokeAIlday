package com.pokeailday.battle.domain
import com.pokeailday.battle.api.BattleFieldState
import com.pokeailday.battle.api.BattleWeather
import com.pokeailday.battle.api.CombatantState
import com.pokeailday.catalog.api.MoveDefinition

internal object MoveAccuracyRules {
    fun evaluate(
        user: CombatantState,
        target: CombatantState,
        move: MoveDefinition,
        field: BattleFieldState,
    ): MoveAccuracy {
        val alwaysHits =
            move.accuracy == null || move.effectId == 18 ||
                (move.id == 87 && field.weather == BattleWeather.RAIN) || (move.id == 59 && field.weather == BattleWeather.HAIL)
        if (!aimsAtOpponent(move) || alwaysHits) return MoveAccuracy(100, false)
        val net = ((user.stages["accuracy"] ?: 0) - (target.stages["evasion"] ?: 0)).coerceIn(-6, 6)
        val base = if (move.id == 87 && field.weather == BattleWeather.SUN) 50 else requireNotNull(move.accuracy)
        return MoveAccuracy(HgssCombatRules.staged(base, net, 3).coerceIn(0, 100), true)
    }

    fun aimsAtOpponent(move: MoveDefinition): Boolean =
        move.damageClass != "status" || (
            !move.selfStats &&
                move.handler !in
                setOf("heal", "rest", "splash", "reset-stages", "escape", "copy-stages", "swap-offense", "swap-defense", "weather")
        )
}
