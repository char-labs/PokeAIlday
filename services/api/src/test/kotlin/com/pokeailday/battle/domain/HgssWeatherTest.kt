package com.pokeailday.battle.domain

import com.pokeailday.battle.api.BattleFieldState
import com.pokeailday.battle.api.BattleWeather
import com.pokeailday.battle.api.CombatantState
import com.pokeailday.catalog.api.BattleCatalogRules
import com.pokeailday.catalog.api.MoveDefinition
import com.pokeailday.catalog.api.SpeciesBattleDefinition
import com.pokeailday.catalog.api.TypeMatchup
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.util.Random

class HgssWeatherTest {
    private val engine = HgssCombatRules()
    private val types =
        listOf(
            "normal",
            "fighting",
            "flying",
            "poison",
            "ground",
            "rock",
            "bug",
            "ghost",
            "steel",
            "fire",
            "water",
            "grass",
            "electric",
            "psychic",
            "ice",
            "dragon",
            "dark",
        )
    private val rules =
        BattleCatalogRules(
            "weather-fixture",
            4,
            "heartgold-soulsilver",
            4,
            emptyList(),
            (1..151).map { SpeciesBattleDefinition(it, listOf("normal"), emptyList()) },
            types.flatMap { a -> types.map { b -> TypeMatchup(a, b, 100) } },
        )

    private fun move(
        id: Int = 241,
        handler: String = "weather",
        type: String = "fire",
        ailment: String? = null,
    ) = MoveDefinition(
        id,
        "fixture",
        "Fixture",
        "검증 기술",
        type,
        if (handler in setOf("weather", "heal", "ailment")) "status" else "special",
        60,
        20,
        100,
        0,
        1,
        handler,
        emptyList(),
        0,
        false,
        ailment,
        100,
        0,
        0,
        0,
        0,
        true,
    )

    private fun fighter(
        side: String = "player",
        types: List<String> = listOf("normal"),
        maxHP: Int = 160,
        hp: Int = maxHP,
    ) = CombatantState(side, side, 50, listOf(maxHP, 100, 100, 100, 100, 100), types, hp, null)

    @Test fun `weather lasts through fifth move phase with four upkeeps and expires before fifth damage`() {
        val field = BattleFieldState()
        val user = fighter()
        val target = fighter("opponent")
        val start = engine.execute(user, target, move(258), rules, Random(1), field)
        assertTrue(start.consumedPP)
        assertEquals("weather-start", start.events.single().kind)
        assertEquals(BattleWeather.HAIL, field.weather)
        assertEquals(5, field.remainingTurns)
        repeat(4) { engine.endRoundWeather(field, listOf(user, target)) }
        assertEquals(120, user.hp)
        assertEquals(120, target.hp)
        assertEquals(BattleWeather.HAIL, field.weather)
        assertEquals(1, field.remainingTurns)
        val expiry = engine.endRoundWeather(field, listOf(user, target))
        assertEquals("weather-end", expiry.single().kind)
        assertEquals(120, user.hp)
        assertNull(field.weather)
        assertEquals(0, field.remainingTurns)
        assertTrue(engine.endRoundWeather(field, listOf(user, target)).isEmpty())
    }

    @Test fun `same weather consumes PP without refreshing and replacement resets five turns`() {
        val field = BattleFieldState(BattleWeather.SUN, 2)
        val user = fighter()
        val target = fighter("opponent")
        val failed = engine.execute(user, target, move(), rules, Random(1), field)
        assertTrue(failed.consumedPP)
        assertEquals("status", failed.events.single().kind)
        assertEquals(2, field.remainingTurns)
        engine.execute(user, target, move(240), rules, Random(1), field)
        assertEquals(BattleWeather.RAIN, field.weather)
        assertEquals(5, field.remainingTurns)
    }

    @Test fun `hail and sand immunity accepts either dual type and residual floors with minimum one`() {
        val cases =
            listOf(
                BattleWeather.HAIL to listOf("ice"),
                BattleWeather.SANDSTORM to listOf("rock", "ground", "steel"),
            )
        for ((weather, immune) in cases) {
            for (type in immune) {
                val protected = fighter(types = listOf("grass", type))
                val exposed = fighter("opponent", maxHP = 159)
                engine.endRoundWeather(BattleFieldState(weather, 5), listOf(protected, exposed))
                assertEquals(160, protected.hp)
                assertEquals(150, exposed.hp)
            }
            val tiny = fighter(maxHP = 15)
            engine.endRoundWeather(BattleFieldState(weather, 5), listOf(tiny, fighter("opponent")))
            assertEquals(14, tiny.hp)
        }
    }

    @Test fun `residual preserves application speed order and stops at first KO`() {
        val fast = fighter("opponent", hp = 1)
        val slow = fighter(hp = 1)
        val events = engine.endRoundWeather(BattleFieldState(BattleWeather.HAIL, 5), listOf(fast, slow))
        assertEquals(listOf("weather-tick", "weather-damage", "faint"), events.map { it.kind })
        assertEquals("opponent", events[1].side)
        assertEquals(0, fast.hp)
        assertEquals(1, slow.hp)
        assertTrue(engine.endRoundWeather(BattleFieldState(BattleWeather.HAIL, 5), listOf(fast, slow)).isEmpty())
    }

    @Test fun `sun and rain have no residual and modify fire water damage but not fixed damage`() {
        val user = fighter()
        val target = fighter("opponent")
        for (weather in listOf(BattleWeather.SUN, BattleWeather.RAIN)) {
            val field = BattleFieldState(weather, 5)
            assertEquals(listOf("weather-tick"), engine.endRoundWeather(field, listOf(user, target)).map { it.kind })
            assertEquals(160, user.hp)
            assertEquals(160, target.hp)
            for (type in listOf("fire", "water")) {
                val attack = move(handler = "damage", type = type)
                val neutral = engine.damage(user, target, attack, rules, 100, false)
                val changed = engine.damage(user, target, attack, rules, 100, false, field)
                val boosted = (weather == BattleWeather.SUN && type == "fire") || (weather == BattleWeather.RAIN && type == "water")
                assertEquals(if (boosted) (neutral - 2) * 3 / 2 + 2 else (neutral - 2) / 2 + 2, changed)
            }
            assertEquals(40, engine.damage(user, target, move(handler = "fixed-40"), rules, 100, false, field))
        }
    }

    @Test fun `sand boosts rock special defense and hail does not grant modern snow defense`() {
        val user = fighter()
        val rock = fighter("opponent", listOf("rock", "water"))
        val attack = move(handler = "damage")
        val normal = engine.damage(user, rock, attack, rules, 100, false)
        assertTrue(engine.damage(user, rock, attack, rules, 100, false, BattleFieldState(BattleWeather.SANDSTORM, 5)) < normal)
        assertEquals(normal, engine.damage(user, rock, attack, rules, 100, false, BattleFieldState(BattleWeather.HAIL, 5)))
    }

    @Test fun `gen four floors burn before weather and adds two before critical damage`() {
        val user = fighter()
        user.status = "burn"
        val attack = move(handler = "damage", type = "water").copy(damageClass = "physical", power = 63)
        val field = BattleFieldState(BattleWeather.RAIN, 5)
        assertEquals(21, engine.damage(user, fighter("opponent"), attack, rules, 100, false, field))
        assertEquals(42, engine.damage(user, fighter("opponent"), attack, rules, 100, true, field))
    }

    @Test fun `weather accuracy bypasses stages for thunder in rain and blizzard in hail`() {
        for ((weather, id) in listOf(BattleWeather.RAIN to 87, BattleWeather.HAIL to 59)) {
            val user = fighter()
            user.stages["accuracy"] = -6
            val target = fighter("opponent")
            target.stages["evasion"] = 6
            val result = engine.execute(user, target, move(id, "damage"), rules, Random(1), BattleFieldState(weather, 5))
            assertFalse(result.events.any { it.missed == true })
            assertTrue(target.hp < 160)
        }
        val sunnyMiss =
            engine.execute(fighter(), fighter("opponent"), move(87, "damage"), rules, Random(1), BattleFieldState(BattleWeather.SUN, 5))
        assertTrue(sunnyMiss.events.single().missed == true)
    }

    @Test fun `weather healing changes only supported sun recovery moves and sun prevents new freeze`() {
        for ((weather, amount) in listOf(null to 80, BattleWeather.SUN to 106, BattleWeather.RAIN to 40, BattleWeather.HAIL to 40)) {
            val field = BattleFieldState(weather, if (weather == null) 0 else 5)
            val user = fighter(hp = 1)
            engine.execute(user, fighter("opponent"), move(235, "heal"), rules, Random(1), field)
            assertEquals(1 + amount, user.hp)
            val recovery = fighter(hp = 1)
            engine.execute(recovery, fighter("opponent"), move(105, "heal"), rules, Random(1), field)
            assertEquals(81, recovery.hp)
        }
        val target = fighter("opponent")
        engine.execute(fighter(), target, move(58, "ailment", "ice", "freeze"), rules, Random(1), BattleFieldState(BattleWeather.SUN, 5))
        assertNull(target.status)
        target.status = "freeze"
        engine.execute(fighter(), target, move(), rules, Random(1), BattleFieldState())
        assertEquals("freeze", target.status)
    }
}
