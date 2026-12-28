package com.pokeailday.battle.domain

import com.pokeailday.battle.api.AbilityActivation
import com.pokeailday.battle.api.BattleAbilities
import com.pokeailday.battle.api.BattleAbility
import com.pokeailday.battle.api.BattleFieldState
import com.pokeailday.battle.api.BattleWeather
import com.pokeailday.battle.api.CombatantState
import com.pokeailday.battle.api.OpponentMoveOption
import com.pokeailday.catalog.api.AbilityEffect
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.util.Random

class BattleAbilityTest {
    private val rules = AbilityRuleFixture.rules
    private val engine = HgssCombatRules()

    private fun fighter(
        ability: Int? = null,
        hp: Int = 500,
        types: List<String> = listOf("normal"),
    ) = CombatantState(
        "opponent",
        "Gengar",
        50,
        listOf(500, 100, 100, 100, 100, 100),
        types,
        hp,
        null,
        ability = BattleAbilities.resolve(ability, rules),
    )

    private fun rng() =
        object : Random(0) {
            override fun nextInt(bound: Int): Int = 0

            override fun nextInt(
                origin: Int,
                bound: Int,
            ): Int = origin
        }

    @Test fun `starter power is gated by type and one third health`() {
        for ((effect, type) in mapOf(AbilityEffect.OVERGROW to "grass", AbilityEffect.BLAZE to "fire", AbilityEffect.TORRENT to "water")) {
            val user = fighter(hp = 166).copy(ability = BattleAbility(65, "starter", effect))
            val move = rules.move(89).copy(type = type)
            assertEquals(60, AbilityInteractions.adjustedPower(40, user, fighter(), move))
            assertEquals(40, AbilityInteractions.adjustedPower(40, user.copy(hp = 167), fighter(), move))
            assertEquals(40, AbilityInteractions.adjustedPower(40, user, fighter(), rules.move(89)))
        }
    }

    @Test fun `levitate blocks earthquake without altering evaluation and prevents enemy choosing it`() {
        val user = fighter().copy(side = "player")
        val target = fighter(26, types = listOf("ghost", "poison"))
        assertEquals(0, engine.damage(user, target, rules.move(89), rules, 100, true))
        assertEquals(500, target.hp)
        val choice =
            ExpectedDamageMoveSelector(engine).select(
                user,
                target,
                listOf(OpponentMoveOption(0, rules.move(89), 10), OpponentMoveOption(1, rules.move(44), 10)),
                rules,
                rng(),
            )
        assertEquals(1, choice!!.slot)
        val result = engine.execute(user, target, rules.move(89), rules, rng())
        assertEquals(500, target.hp)
        assertTrue(result.consumedPP)
        assertEquals(AbilityActivation.IMMUNE, result.events.last().abilityAction)
    }

    @Test fun `levitate does not block sand attack and mold breaker never cancels flying type immunity`() {
        val user = fighter().copy(side = "player")
        val target = fighter(26)
        engine.execute(user, target, rules.move(28), rules, rng())
        assertEquals(-1, target.stages["accuracy"])
        val breaker = fighter(104).copy(side = "player")
        assertTrue(engine.damage(breaker, target, rules.move(89), rules, 100, false) > 0)
        assertEquals(0, engine.damage(breaker, fighter(26, types = listOf("flying")), rules.move(89), rules, 100, false))
    }

    @Test fun `water volt and dry skin absorb once even multi hit full health and prediction is side effect free`() {
        val user = fighter().copy(side = "player")
        for ((ability, moveId) in listOf(11 to 55, 10 to 85, 87 to 55)) {
            val target = fighter(ability, hp = 100)
            val move = rules.move(moveId).copy(handler = "multi")
            assertEquals(0, engine.damage(user, target, move, rules, 100, false))
            assertEquals(100, target.hp)
            val result = engine.execute(user, target, move, rules, rng())
            assertEquals(225, target.hp)
            assertEquals(1, result.events.count { it.abilityAction == AbilityActivation.HEAL })
            assertTrue(result.consumedPP)
            target.hp = 500
            engine.execute(user, target, move, rules, rng())
            assertEquals(500, target.hp)
        }
    }

    @Test fun `gen four volt absorb intercepts thunder wave without paralysis and soundproof blocks growl`() {
        val user = fighter().copy(side = "player")
        val volt = fighter(10, hp = 100)
        engine.execute(user, volt, rules.move(86), rules, rng())
        assertEquals(225, volt.hp)
        assertNull(volt.status)
        val proof = fighter(43)
        val growl = rules.move(45)
        assertTrue(growl.sound)
        val result = engine.execute(user, proof, growl, rules, rng())
        assertTrue(proof.stages.isEmpty())
        assertTrue(result.consumedPP)
        assertEquals(AbilityActivation.IMMUNE, result.events.last().abilityAction)
        assertNull(ExpectedDamageMoveSelector(engine).select(user, proof, listOf(OpponentMoveOption(0, growl, 5)), rules, rng()))
    }

    @Test fun `flash fire is nonstacking boosts own fire attacks but frozen HGSS target takes damage and thaws`() {
        val user = fighter().copy(side = "player")
        val target = fighter(18)
        val flame = rules.move(53)
        val neutral = fighter()
        val before = engine.damage(target, neutral, flame, rules, 100, false)
        engine.execute(user, target, flame, rules, rng())
        val boosted = engine.damage(target, neutral, flame, rules, 100, false)
        assertTrue(boosted > before)
        assertEquals(1, target.conditions["flash-fire"])
        val again = engine.execute(user, target, flame, rules, rng())
        assertEquals(boosted, engine.damage(target, neutral, flame, rules, 100, false))
        assertEquals(AbilityActivation.IMMUNE, again.events.last().abilityAction)
        val frozen = fighter(18).also { it.status = "freeze" }
        val result = engine.execute(user, frozen, flame, rules, rng())
        assertTrue(frozen.hp < 500)
        assertFalse(frozen.status == "freeze")
        assertFalse(result.events.any { it.abilityAction == AbilityActivation.BOOST })
    }

    @Test fun `mold breaker bypasses absorption soundproof and armor but does not suppress own target weather hook`() {
        val breaker = fighter(104).copy(side = "player")
        for ((ability, id) in listOf(11 to 55, 10 to 85, 18 to 53, 87 to 55)) {
            assertTrue(engine.damage(breaker, fighter(ability), rules.move(id), rules, 100, false) > 0)
        }
        val proof = fighter(43)
        engine.execute(breaker, proof, rules.move(45), rules, rng())
        assertEquals(-1, proof.stages["attack"])
        val armor = fighter(4)
        assertTrue(
            engine.damage(breaker, armor, rules.move(33), rules, 100, true) >
                engine.damage(breaker, armor, rules.move(33), rules, 100, false),
        )
    }

    @Test fun `armor prevents rolled critical damage and multi hit emits at most one armor explanation`() {
        val user = fighter().copy(side = "player")
        for (id in listOf(4, 75)) {
            val target = fighter(id)
            assertEquals(
                engine.damage(user, target, rules.move(31), rules, 100, false),
                engine.damage(user, target, rules.move(31), rules, 100, true),
            )
            val result = engine.execute(user, target, rules.move(31), rules, rng())
            assertFalse(result.events.any { it.critical == true })
            assertEquals(1, result.events.count { it.abilityAction == AbilityActivation.CRITICAL_BLOCK })
        }
    }

    @Test fun `dry skin fire weakness is removed by mold breaker and sunny rainy upkeep is shared`() {
        val user = fighter().copy(side = "player")
        val target = fighter(87, hp = 250)
        val normal = engine.damage(user, fighter(), rules.move(53), rules, 100, false)
        assertTrue(engine.damage(user, target, rules.move(53), rules, 100, false) > normal)
        assertEquals(normal, engine.damage(fighter(104), target, rules.move(53), rules, 100, false))
        val wet = engine.endRoundWeather(BattleFieldState(BattleWeather.RAIN, 2), listOf(target, user))
        assertEquals(312, target.hp)
        assertTrue(wet.any { it.abilityAction == AbilityActivation.WEATHER_HEAL })
        val sun = engine.endRoundWeather(BattleFieldState(BattleWeather.SUN, 2), listOf(target, user))
        assertEquals(250, target.hp)
        assertTrue(sun.any { it.abilityAction == AbilityActivation.WEATHER_DAMAGE })
        val before = target.hp
        engine.endRoundWeather(BattleFieldState(BattleWeather.SUN, 1), listOf(target, user))
        assertEquals(before, target.hp)
    }

    @Test fun `missed absorb attack never heals and old catalogs activate no descriptors`() {
        val user = fighter().copy(side = "player")
        user.stages["accuracy"] = -6
        val target = fighter(11, hp = 100)
        val miss =
            object : Random(0) {
                override fun nextInt(bound: Int): Int = bound - 1
            }
        val result = engine.execute(user, target, rules.move(55), rules, miss)
        assertEquals(100, target.hp)
        assertTrue(result.events.any { it.missed == true })
        assertFalse(result.events.any { it.kind == "ability" })
        assertNull(BattleAbilities.resolve(26, BattleRuleFixture.rules))
    }
}
