package com.pokeailday.gamesync

import com.pokeailday.catalog.api.PokemonNature
import com.pokeailday.gamesync.application.PokemonStats
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class PokemonStatsTests {
    @Test fun `level 50 Bulbasaur uses IV bounds and floors nature after stat calculation`() {
        val base = listOf(45, 49, 49, 65, 65, 45)
        val neutral = PokemonNature("hardy", 1, 1)
        assertEquals(listOf(105, 54, 54, 70, 70, 50), PokemonStats.calculate(base, List(6) { 0 }, 50, neutral))
        assertEquals(listOf(120, 69, 69, 85, 85, 65), PokemonStats.calculate(base, List(6) { 31 }, 50, neutral))
        assertEquals(listOf(120, 75, 69, 76, 85, 65), PokemonStats.calculate(base, List(6) { 31 }, 50, PokemonNature("adamant", 1, 3)))
        assertThrows(IllegalArgumentException::class.java) { PokemonStats.calculate(base, List(6) { 32 }, 50, neutral) }
    }

    @Test fun `capture uses integer ball and status corrections`() {
        val ordinary = PokemonStats.captureThreshold(30, 30, 45, 10, null)
        assertTrue(PokemonStats.captureThreshold(1, 30, 45, 10, null) > ordinary)
        assertTrue(PokemonStats.captureThreshold(30, 30, 45, 20, null) > ordinary)
        assertTrue(PokemonStats.captureThreshold(30, 30, 45, 10, "sleep") > ordinary)
        assertEquals(65536, PokemonStats.captureThreshold(1, 30, 255, 20, "sleep"))
        assertThrows(IllegalArgumentException::class.java) { PokemonStats.captureThreshold(0, 30, 45, 10, null) }
    }
}
