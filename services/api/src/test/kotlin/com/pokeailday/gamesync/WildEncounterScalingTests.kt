package com.pokeailday.gamesync

import com.pokeailday.catalog.api.EncounterScaling
import com.pokeailday.gamesync.application.PartyIndividual
import com.pokeailday.gamesync.application.WildEncounterScaling
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.util.Random

class WildEncounterScalingTests {
    private val exact = EncounterScaling(0, 0, 0, 0, 1, 100)

    @Test fun `even party uses floored median separately for every IV`() {
        val party =
            listOf(
                PartyIndividual(10, listOf(0, 30, 2, 28, 4, 26)),
                PartyIndividual(21, listOf(31, 3, 25, 7, 19, 11)),
            )
        val wild = WildEncounterScaling.generate(party, exact, Random(1))
        assertEquals(15, wild.level)
        assertEquals(listOf(15, 16, 13, 17, 11, 18), wild.ivs)
    }

    @Test fun `party outlier does not determine encounter and policy bounds clamp before sampling`() {
        val policy = EncounterScaling(-2, 2, -5, 5, 2, 100)
        val party = listOf(PartyIndividual(1, List(6) { 0 }), PartyIndividual(20, List(6) { 31 }), PartyIndividual(100, List(6) { 30 }))
        val random = Random(44)
        repeat(100) {
            val wild = WildEncounterScaling.generate(party, policy, random)
            assertTrue(wild.level in 18..22)
            assertTrue(wild.ivs.all { it in 25..31 })
        }
        assertEquals(
            2,
            WildEncounterScaling.generate(listOf(PartyIndividual(1, List(6) { 0 })), exact.copy(minimumLevel = 2), random).level,
        )
        assertEquals(List(6) { 0 }, WildEncounterScaling.generate(listOf(PartyIndividual(100, List(6) { 0 })), exact, random).ivs)
    }

    @Test fun `legacy members contribute levels without invented IVs`() {
        val party = listOf(PartyIndividual(1, null), PartyIndividual(20, List(6) { 12 }), PartyIndividual(100, null))
        val mixed = WildEncounterScaling.generate(party, exact, Random(2))
        assertEquals(20, mixed.level)
        assertEquals(List(6) { 12 }, mixed.ivs)
        val legacy = WildEncounterScaling.generate(listOf(PartyIndividual(5, null)), exact, Random(3))
        assertEquals(5, legacy.level)
        assertTrue(legacy.ivs.all { it in 0..31 })
        assertThrows(IllegalArgumentException::class.java) { PartyIndividual(5, listOf(1)) }
    }
}
