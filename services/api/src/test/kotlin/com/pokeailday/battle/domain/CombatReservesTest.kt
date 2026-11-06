package com.pokeailday.battle.domain

import com.pokeailday.battle.api.BattleFieldState
import com.pokeailday.battle.api.BattleWeather
import com.pokeailday.battle.api.CombatReserves
import com.pokeailday.battle.api.CombatantState
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class CombatReservesTest {
    private val engine = HgssCombatRules()

    private fun fighter(
        side: String,
        hp: Int,
    ) = CombatantState(side, side, 50, List(6) { 160 }, listOf("normal"), hp, null)

    @Test fun `weather continues after a faint when a living replacement exists`() {
        val player = fighter("player", 1)
        val opponent = fighter("opponent", 160)
        val field = BattleFieldState(BattleWeather.HAIL, 5)
        val events = engine.endRoundWeather(field, listOf(player, opponent), CombatReserves(player = 1))
        assertEquals(0, player.hp)
        assertEquals(150, opponent.hp)
        assertEquals(4, field.remainingTurns)
        assertEquals(listOf("player", "opponent"), events.filter { it.kind == "weather-damage" }.map { it.side })
    }

    @Test fun `weather stops immediately when the final opponent faints`() {
        val player = fighter("player", 1)
        val opponent = fighter("opponent", 1)
        val events =
            engine.endRoundWeather(
                BattleFieldState(BattleWeather.HAIL, 5),
                listOf(opponent, player),
                CombatReserves(player = 1),
            )
        assertEquals(0, opponent.hp)
        assertEquals(1, player.hp)
        assertEquals(1, events.count { it.kind == "weather-damage" })
    }
}
