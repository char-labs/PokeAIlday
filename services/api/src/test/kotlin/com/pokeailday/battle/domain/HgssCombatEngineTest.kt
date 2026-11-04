package com.pokeailday.battle.domain

import com.pokeailday.battle.api.CombatantState
import com.pokeailday.catalog.api.BattleCatalogRules
import com.pokeailday.catalog.api.MoveDefinition
import com.pokeailday.catalog.api.MoveStageChange
import com.pokeailday.catalog.api.SpeciesBattleDefinition
import com.pokeailday.catalog.api.TypeMatchup
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.util.Random

class HgssCombatEngineTest {
    private val engine = HgssCombatRules()

    private fun move(
        type: String = "fire",
        damageClass: String = "special",
        handler: String = "damage",
        changes: List<MoveStageChange> = emptyList(),
        self: Boolean = false,
        chance: Int = 0,
        priority: Int = 0,
        ailment: String? = null,
    ) = MoveDefinition(
        1,
        "fixture",
        "Fixture",
        "검증 기술",
        type,
        damageClass,
        if (damageClass == "status") 0 else 60,
        20,
        100,
        priority,
        1,
        handler,
        changes,
        chance,
        self,
        ailment,
        100,
        0,
        0,
        0,
        0,
        true,
    )

    private fun rules(): BattleCatalogRules {
        val types =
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
        val factors =
            mapOf(
                "fire/grass" to 200,
                "fire/bug" to 200,
                "fire/water" to 50,
                "fire/dragon" to 50,
                "fire/rock" to 50,
                "electric/ground" to 0,
                "normal/ghost" to 0,
                "ghost/steel" to 50,
            )
        return BattleCatalogRules(
            "fixture",
            4,
            "heartgold-soulsilver",
            4,
            listOf(move()),
            (1..151).map { SpeciesBattleDefinition(it, listOf("normal"), emptyList()) },
            types.flatMap { a -> types.map { d -> TypeMatchup(a, d, factors["$a/$d"] ?: 100) } },
        )
    }

    private fun fighter(
        side: String = "player",
        types: List<String> = listOf("fire"),
        hp: Int = 100,
    ) = CombatantState(side, side, 50, List(6) { 100 }, types, hp, null)

    @Test fun `dual types multiply to four quarter and zero and immunity never does one damage`() {
        val rules = rules()
        val user = fighter()
        val neutral = engine.damage(user, fighter("opponent", listOf("normal")), move(), rules, 100, false)
        assertEquals(neutral * 4, engine.damage(user, fighter("opponent", listOf("grass", "bug")), move(), rules, 100, false))
        assertEquals(neutral / 4, engine.damage(user, fighter("opponent", listOf("water", "dragon")), move(), rules, 100, false))
        assertEquals(0, engine.damage(user, fighter("opponent", listOf("ground")), move("electric"), rules, 100, false))
        val immune = fighter("opponent", listOf("ghost"))
        val result = engine.execute(user, immune, move("normal", "physical"), rules, Random(1))
        assertEquals(100, immune.hp)
        assertEquals(0, result.events.first().effectiveness)
    }

    @Test fun `physical and special moves choose different actual stats and STAB applies`() {
        val user = CombatantState("player", "p", 50, listOf(100, 10, 100, 200, 100, 100), listOf("fire"), 100, null)
        val target = CombatantState("opponent", "o", 50, listOf(100, 100, 200, 100, 10, 100), listOf("normal"), 100, null)
        val physical = engine.damage(user, target, move("fire", "physical"), rules(), 100, false)
        val special = engine.damage(user, target, move(), rules(), 100, false)
        assertTrue(special > physical * 10)
        val noStab = user.copy(types = listOf("water"))
        assertTrue(engine.damage(user, target, move(), rules(), 100, false) > engine.damage(noStab, target, move(), rules(), 100, false))
    }

    @Test fun `pure stat moves never deal damage and clamp actual changes at plus minus six`() {
        val user = fighter()
        val target = fighter("opponent")
        val boost = move(damageClass = "status", handler = "stage", changes = listOf(MoveStageChange("attack", 2)), self = true)
        repeat(3) { engine.execute(user, target, boost, rules(), Random(1)) }
        val capped = engine.execute(user, target, boost, rules(), Random(1))
        assertEquals(6, user.stages["attack"])
        assertEquals(0, capped.events.single().stages)
        val lower = move(damageClass = "status", handler = "stage", changes = listOf(MoveStageChange("defense", -2)))
        repeat(4) { engine.execute(user, target, lower, rules(), Random(1)) }
        assertEquals(-6, target.stages["defense"])
        assertEquals(100, target.hp)
        assertEquals(100, user.hp)
    }

    @Test fun `damage secondary effects change user or opponent with configured probability`() {
        val user = fighter()
        val target = fighter("opponent")
        val selfDrop =
            move(changes = listOf(MoveStageChange("defense", -1), MoveStageChange("special-defense", -1)), self = true, chance = 100)
        engine.execute(user, target, selfDrop, rules(), Random(2))
        assertEquals(-1, user.stages["defense"])
        assertNull(target.stages["defense"])
        val noChance = move(changes = listOf(MoveStageChange("speed", -1)), chance = 0)
        engine.execute(user, target, noChance, rules(), Random(3))
        assertNull(target.stages["speed"])
    }

    @Test fun `priority beats speed and critical ignores negative attack positive defense`() {
        val user = fighter()
        val target = fighter("opponent")
        user.stages["speed"] = -6
        target.stages["speed"] = 6
        assertTrue(engine.goesFirst(user, move(priority = 1), target, move(), Random(1)))
        assertFalse(engine.goesFirst(user, move(), target, move(), Random(1)))
        user.stages["attack"] = -6
        target.stages["defense"] = 6
        val physical = move("normal", "physical")
        assertTrue(
            engine.damage(user, target, physical, rules(), 100, true) > engine.damage(user, target, physical, rules(), 100, false) * 4,
        )
    }

    @Test fun `generation four paralysis affects electric Pokemon and burn halves only physical damage`() {
        val user = fighter()
        val electric = fighter("opponent", listOf("electric"))
        engine.execute(user, electric, move("electric", "status", "ailment", ailment = "paralysis"), rules(), Random(1))
        assertEquals("paralysis", electric.status)
        val physical = move("normal", "physical")
        val normal = engine.damage(user, electric, physical, rules(), 100, false)
        val special = engine.damage(user, electric, move(), rules(), 100, false)
        user.status = "burn"
        assertEquals((normal - 2) / 2 + 2, engine.damage(user, electric, physical, rules(), 100, false))
        assertEquals(special, engine.damage(user, electric, move(), rules(), 100, false))
    }
}
