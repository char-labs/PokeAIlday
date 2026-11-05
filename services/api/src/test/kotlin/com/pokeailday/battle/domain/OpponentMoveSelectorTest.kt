package com.pokeailday.battle.domain

import com.pokeailday.battle.api.BattleFieldState
import com.pokeailday.battle.api.BattleWeather
import com.pokeailday.battle.api.CombatantState
import com.pokeailday.battle.api.OpponentMoveOption
import com.pokeailday.catalog.api.MoveDefinition
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.util.Random

class OpponentMoveSelectorTest {
    private val rules = BattleRuleFixture.rules
    private val engine = HgssCombatRules()
    private val selector = ExpectedDamageMoveSelector(engine)

    private fun fighter(
        types: List<String> = listOf("normal"),
        hp: Int = 1000,
        attack: Int = 80,
        special: Int = 80,
    ) = CombatantState("opponent", "Fixture", 50, listOf(1000, attack, 80, special, 80, 80), types, hp, null)

    private fun attack(
        type: String,
        power: Int = 60,
        accuracy: Int? = 100,
    ): MoveDefinition =
        rules.move(53).copy(type = type, power = power, accuracy = accuracy, effectId = 1, handler = "damage", damageClass = "special")

    private fun option(
        slot: Int,
        move: MoveDefinition,
        pp: Int = 10,
    ) = OpponentMoveOption(slot, move, pp)

    @Test fun `equal attacks prefer fourfold then twofold weaknesses without changing damage multipliers`() {
        val actor = fighter(listOf("water"))
        val dual = fighter(listOf("grass", "bug"))
        val choices = listOf(option(3, attack("normal")), option(7, attack("ice")), option(9, attack("fire")))
        val fourfold = selector.select(actor, dual, choices, rules, Random(0))!!
        assertEquals(9, fourfold.slot)
        assertEquals(400, fourfold.effectiveness)
        val twofold = selector.select(actor, dual, choices.take(2), rules, Random(0))!!
        assertEquals(7, twofold.slot)
        assertEquals(200, twofold.effectiveness)
    }

    @Test fun `strong twofold attack beats weak fourfold attack and overkill is capped`() {
        val choices = listOf(option(0, attack("fire", 10)), option(1, attack("ice", 120)))
        assertEquals(1, selector.select(fighter(), fighter(listOf("grass", "bug")), choices, rules, Random(0))!!.slot)
        val choice = selector.select(fighter(), fighter(listOf("grass", "bug"), hp = 1), choices, rules, Random(0))!!
        assertEquals(0, choice.slot)
        assertEquals(1.0, choice.expectedDamage)
        assertEquals(
            1,
            selector
                .select(
                    fighter(),
                    fighter(hp = 1),
                    listOf(option(0, attack("fire", 200, 50)), option(1, attack("ice", 10))),
                    rules,
                    Random(0),
                )!!
                .slot,
        )
    }

    @Test fun `physical special stages burn and same type bonus use the real damage calculator`() {
        val physical = attack("normal", 80).copy(damageClass = "physical")
        val special = attack("normal", 80)
        val choices = listOf(option(0, physical), option(1, special))
        assertEquals(0, selector.select(fighter(attack = 150, special = 30), fighter(), choices, rules, Random(0))!!.slot)
        val burned = fighter().also { it.status = "burn" }
        assertEquals(1, selector.select(burned, fighter(), choices, rules, Random(0))!!.slot)
        val defended = fighter().also { it.stages["defense"] = 6 }
        assertEquals(1, selector.select(fighter(), defended, choices, rules, Random(0))!!.slot)
        assertEquals(
            1,
            selector
                .select(
                    fighter(listOf("fire")),
                    fighter(),
                    listOf(option(0, attack("ice")), option(1, attack("fire"))),
                    rules,
                    Random(0),
                )!!
                .slot,
        )
    }

    @Test fun `weather dependent accuracy and damage share execution rules`() {
        val thunder = rules.move(87)
        val sure = rules.move(129).copy(power = 100, damageClass = "special")
        val choices = listOf(option(0, thunder), option(1, sure))
        val actor = fighter(listOf("grass"))
        val target = fighter()
        assertEquals(1, selector.select(actor, target, choices, rules, Random(0))!!.slot)
        val wet = selector.select(actor, target, choices, rules, Random(0), BattleFieldState(BattleWeather.RAIN, 5))!!
        assertEquals(0, wet.slot)
        assertEquals(100, wet.accuracy)
        assertEquals(1, selector.select(actor, target, choices, rules, Random(0), BattleFieldState(BattleWeather.SUN, 5))!!.slot)
        val sunny =
            selector.select(
                actor,
                target,
                listOf(option(0, attack("water")), option(1, attack("fire"))),
                rules,
                Random(0),
                BattleFieldState(BattleWeather.SUN, 5),
            )!!
        assertEquals(1, sunny.slot)
        actor.stages["accuracy"] = -6
        target.stages["evasion"] = 6
        val evasion =
            selector.select(
                actor,
                target,
                listOf(option(0, attack("fire", 100)), option(1, sure.copy(power = 50))),
                rules,
                Random(0),
            )!!
        assertEquals(1, evasion.slot)
    }

    @Test fun `immunity exhausted PP and unsupported moves cannot win while fixed damage has no fake weakness bonus`() {
        val ghost = fighter(listOf("ghost"))
        val choices =
            listOf(
                option(0, attack("normal", 200)),
                option(1, attack("fire", 60), 0),
                option(2, attack("ice", 200).copy(supported = false)),
                option(3, attack("dark", 20)),
            )
        assertEquals(3, selector.select(fighter(), ghost, choices, rules, Random(0))!!.slot)
        assertNull(selector.select(fighter(), ghost, choices.take(3), rules, Random(0)))
        val fixed = selector.select(fighter(), fighter(listOf("dragon")), listOf(option(0, rules.move(82))), rules, Random(0))!!
        assertEquals(40.0, fixed.expectedDamage)
        assertEquals(100, fixed.effectiveness)
        assertNull(selector.select(fighter(), ghost, listOf(option(0, rules.move(69))), rules, Random(0)))
        assertNull(selector.select(fighter(), fighter(), emptyList(), rules, Random(0)))
    }

    @Test fun `double and multi hit expectations include hit counts accuracy and HP caps`() {
        val actor = fighter(listOf("water"))
        val target = fighter()
        for ((id, hits) in listOf(24 to 2.0, 31 to 3.0)) {
            val move = rules.move(id)
            val actual = selector.select(actor, target, listOf(option(0, move)), rules, Random(0))!!
            val perHit = (85..100).map { engine.damage(actor, target, move, rules, it, false) }.average()
            assertEquals(perHit * hits * (move.accuracy!! / 100.0), actual.expectedDamage, 1e-9)
            val capped = selector.select(actor, fighter(hp = 1), listOf(option(0, move)), rules, Random(0))!!
            assertTrue(capped.expectedDamage <= 1)
        }
    }

    @Test fun `utility fallback avoids full health healing saturated stages duplicate ailments and weather`() {
        val actor = fighter(hp = 500).also { it.stages["attack"] = 6 }
        val target = fighter(listOf("steel")).also { it.stages["attack"] = -6 }
        val choices =
            listOf(
                option(0, rules.move(105)),
                option(1, rules.move(14)),
                option(2, rules.move(45)),
                option(3, rules.move(77)),
                option(4, rules.move(150)),
            )
        assertEquals(0, selector.select(actor, target, choices, rules, Random(0))!!.slot)
        actor.hp = actor.maximumHP
        assertNull(selector.select(actor, target, choices, rules, Random(0)))
        val weather = option(0, rules.move(240))
        assertNotNull(selector.select(actor, target, listOf(weather), rules, Random(0)))
        assertNull(selector.select(actor, target, listOf(weather), rules, Random(0), BattleFieldState(BattleWeather.RAIN, 5)))
        target.status = "poison"
        assertNull(selector.select(actor, target, listOf(option(0, rules.move(86))), rules, Random(0)))
    }

    @Test fun `evaluation changes no state and consumes randomness only for a true tie`() {
        val actor = fighter()
        val target = fighter(listOf("grass", "bug"))
        val field = BattleFieldState(BattleWeather.SUN, 4)
        val beforeActor = actor.copy(stages = actor.stages.toMutableMap(), conditions = actor.conditions.toMutableMap())
        val beforeTarget = target.copy(stages = target.stages.toMutableMap(), conditions = target.conditions.toMutableMap())
        val options = listOf(option(0, attack("normal")), option(1, attack("fire")))
        val noRoll =
            object : Random(0) {
                override fun nextInt(bound: Int): Int = error("Evaluation consumed battle RNG")
            }
        selector.select(actor, target, options, rules, noRoll, field)
        assertEquals(beforeActor, actor)
        assertEquals(beforeTarget, target)
        assertEquals(4, field.remainingTurns)
        assertEquals(10, options[0].pp)
        val ties = listOf(option(0, attack("fire")), option(1, attack("fire")))
        var calls = 0
        val rng =
            object : Random(9) {
                override fun nextInt(bound: Int): Int {
                    calls++
                    return super.nextInt(bound)
                }
            }
        val first = selector.select(actor, target, ties, rules, rng, field)
        assertEquals(1, calls)
        assertEquals(first, selector.select(actor, target, ties, rules, Random(9), field))
    }
}
