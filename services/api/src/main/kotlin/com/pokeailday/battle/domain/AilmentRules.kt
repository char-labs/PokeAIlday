package com.pokeailday.battle.domain
import com.pokeailday.battle.api.BattleFieldState
import com.pokeailday.battle.api.BattleWeather
import com.pokeailday.battle.api.CombatantState
import com.pokeailday.catalog.api.MoveDefinition

internal object AilmentRules {
    fun canApply(
        target: CombatantState,
        move: MoveDefinition,
        field: BattleFieldState,
    ): Boolean {
        val status = move.ailment ?: return false
        if (target.hp <= 0) return false
        if (status == "confusion") return !target.conditions.containsKey("confusion")
        if (target.status != null) return false
        return !(
            (status == "poison" && target.types.any { it in setOf("poison", "steel") }) ||
                (status == "burn" && "fire" in target.types) ||
                (status == "freeze" && ("ice" in target.types || field.weather == BattleWeather.SUN)) ||
                (move.identifier == "thunder-wave" && "ground" in target.types)
        )
    }
}
