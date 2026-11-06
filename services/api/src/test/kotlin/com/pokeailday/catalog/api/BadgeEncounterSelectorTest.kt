package com.pokeailday.catalog.api

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import tools.jackson.databind.json.JsonMapper
import tools.jackson.module.kotlin.KotlinModule
import java.util.Random

class BadgeEncounterSelectorTest {
    private val mapper =
        JsonMapper
            .builder()
            .addModule(KotlinModule.Builder().build())
            .build()
    private val policy =
        mapper.readValue(
            resource("/reference/badge-encounters-v1.json"),
            BadgeEncounterPolicy::class.java,
        )
    private val original =
        mapper.readValue(
            resource("/migrations/V2__wild_catalog.sql")
                .substringAfter("'wild-pokemon', '")
                .substringBefore("'::jsonb")
                .replace("''", "'"),
            WildRules::class.java,
        )
    private val rules = original.copy(badgeEncounterPolicy = policy)

    private fun resource(path: String): String {
        val stream = requireNotNull(javaClass.getResourceAsStream(path))
        return stream.bufferedReader().use { it.readText() }
    }

    private fun rolls(vararg values: Int): Random =
        object : Random(0) {
            private var index = 0

            override fun nextInt(bound: Int): Int = values[index++].also { require(it in 0 until bound) }
        }

    private fun choose(
        badge: Int,
        caught: Set<Int> = emptySet(),
        counter: Int = 0,
        vararg values: Int,
    ): BadgeEncounterChoice = BadgeEncounterSelector.select(rules, badge, caught, counter, rolls(*values))

    @Test
    fun `all nine badge distributions total one hundred percent and locked species have zero probability`() {
        assertEquals(151, policy.species.size)
        for (tier in policy.tiers) {
            val eligible = policy.species.filter { it.minimumBadges <= tier.badgeCount && it.weight > 0 }
            val total =
                eligible.sumOf { member ->
                    val groupTotal = eligible.filter { it.category == member.category }.sumOf { it.weight }
                    tier.basisPoints.getValue(member.category).toDouble() / 10000 * member.weight / groupTotal
                }
            assertEquals(1.0, total, 0.000000000001)
            assertTrue(eligible.none { it.dexNumber == 151 })
            assertTrue(eligible.none { it.category == EncounterRarity.L && tier.badgeCount < 7 })
        }
        val tierEight = policy.tiers.single { it.badgeCount == 8 }
        assertEquals(50, tierEight.basisPoints.getValue(EncounterRarity.L))
        assertEquals(3, policy.species.single { it.dexNumber == 144 }.weight)
        assertEquals(1, policy.species.single { it.dexNumber == 150 }.weight)
        assertEquals(0.0015, 50.0 / 10000 * 3 / 10, 0.000000000001)
        assertEquals(0.0005, 50.0 / 10000 * 1 / 10, 0.000000000001)
    }

    @Test
    fun `integer rolls obey exact group boundaries and minimum badge unlocks`() {
        assertEquals(10, choose(0, values = intArrayOf(8999, 0)).species.dexNumber)
        assertEquals(29, choose(0, values = intArrayOf(9000, 0)).species.dexNumber)
        val beforeLegendary = choose(6, values = intArrayOf(9999, 0))
        assertFalse(beforeLegendary.species.dexNumber in setOf(144, 145, 146, 150))
        assertEquals(0, beforeLegendary.nextNonLegendaryCount)
        val bird = choose(7, values = intArrayOf(9999, 0))
        assertEquals(144, bird.species.dexNumber)
        assertEquals(50, bird.minimumLevel)
        val mewtwo = choose(8, values = intArrayOf(9999, 9))
        assertEquals(150, mewtwo.species.dexNumber)
        assertEquals(70, mewtwo.minimumLevel)
    }

    @Test
    fun `fortieth encounter guarantees only an unlocked uncaught legendary and resets the counter`() {
        val ordinary = choose(7, counter = 38, values = intArrayOf(0, 0))
        assertEquals(39, ordinary.nextNonLegendaryCount)
        assertFalse(ordinary.guaranteedLegendary)
        val guaranteed = choose(7, counter = 39, values = intArrayOf(0))
        assertEquals(144, guaranteed.species.dexNumber)
        assertTrue(guaranteed.guaranteedLegendary)
        assertEquals(0, guaranteed.nextNonLegendaryCount)
        val onlyMewtwo = choose(8, setOf(144, 145, 146), 39, 0)
        assertEquals(150, onlyMewtwo.species.dexNumber)
        assertTrue(onlyMewtwo.guaranteedLegendary)
    }

    @Test
    fun `natural legendary prioritizes missing history while completed collections disable guarantee`() {
        val missingBird = choose(7, setOf(144, 145), 12, 9999, 0)
        assertEquals(146, missingBird.species.dexNumber)
        assertEquals(0, missingBird.nextNonLegendaryCount)
        val completed = choose(7, setOf(144, 145, 146), 39, 0, 0)
        assertEquals(10, completed.species.dexNumber)
        assertFalse(completed.guaranteedLegendary)
        assertEquals(0, completed.nextNonLegendaryCount)
        val duplicate = choose(8, setOf(144, 145, 146, 150), 39, 9999, 0)
        assertEquals(144, duplicate.species.dexNumber)
        assertFalse(duplicate.guaranteedLegendary)
    }

    @Test
    fun `minimum wild levels preserve evolution floors without changing the selection pool`() {
        assertEquals(30, policy.species.single { it.dexNumber == 148 }.minimumLevel)
        assertEquals(55, policy.species.single { it.dexNumber == 149 }.minimumLevel)
        assertEquals(36, policy.species.single { it.dexNumber == 6 }.minimumLevel)
        assertEquals(2, policy.species.single { it.dexNumber == 16 }.minimumLevel)
    }

    @Test
    fun `published migration carries the exact reference policy and old catalogs remain backward compatible`() {
        val migration = resource("/migrations/V16__badge_encounters.sql")
        val json = migration.substringAfter("'{badgeEncounterPolicy}', '").substringBefore("'::jsonb")
        assertEquals(policy, mapper.readValue(json, BadgeEncounterPolicy::class.java))
        assertNull(original.badgeEncounterPolicy)
        val oldChoice = BadgeEncounterSelector.select(original, 0, emptySet(), 0, rolls(145))
        assertEquals(149, oldChoice.species.dexNumber)
        assertNull(oldChoice.policyVersion)
        assertEquals(0, oldChoice.nextNonLegendaryCount)
    }

    @Test
    fun `malformed policies and invalid caller progress fail closed`() {
        assertThrows(IllegalArgumentException::class.java) { policy.copy(species = policy.species.dropLast(1)) }
        val emptyGroup =
            policy.tiers[0].copy(
                basisPoints = policy.tiers[0].basisPoints + mapOf(EncounterRarity.C to 8999, EncounterRarity.E to 1),
            )
        assertThrows(IllegalArgumentException::class.java) { policy.copy(tiers = listOf(emptyGroup) + policy.tiers.drop(1)) }
        assertThrows(IllegalArgumentException::class.java) { choose(9, values = intArrayOf(0, 0)) }
        assertThrows(IllegalArgumentException::class.java) { choose(8, counter = 40, values = intArrayOf(0, 0)) }
        assertThrows(IllegalArgumentException::class.java) { choose(8, setOf(152), values = intArrayOf(0, 0)) }
    }
}
