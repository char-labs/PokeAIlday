package com.pokeaildaytests.battle

import com.pokeailday.battle.application.HgssCombatService
import com.pokeailday.battle.application.OpponentMoveSelectionService
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.BattleCatalogRules
import com.pokeailday.catalog.api.PublishedBattleCatalog
import com.pokeailday.catalog.api.PublishedWildCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.application.BattleTurnService
import com.pokeailday.gamesync.application.MoveLearningService
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveBattle
import com.pokeailday.gamesync.domain.snapshot.SaveIndividualStats
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.json.JsonMapper
import tools.jackson.module.kotlin.KotlinModule
import java.util.Random
import java.util.UUID

class WeatherTurnServiceTest {
    private val mapper =
        JsonMapper
            .builder()
            .addModule(KotlinModule.Builder().build())
            .build()
    private val codec = GameSnapshotCodec(mapper)
    private val rules =
        run {
            val sql =
                requireNotNull(javaClass.getResourceAsStream("/migrations/V6__hgss_battle_catalog.sql"))
                    .bufferedReader()
                    .use { it.readText() }
            val json =
                sql
                    .substringAfter("'battle-policy', '")
                    .substringBefore("'::jsonb")
                    .replace("''", "'")
            val original = mapper.readValue(json, BattleCatalogRules::class.java)
            val weatherMoves =
                original.moves.map {
                    if (it.id in setOf(201, 240, 241, 258)) it.copy(handler = "weather", supported = true) else it
                }
            original.copy(moves = weatherMoves)
        }
    private val catalogs =
        object : BattleCatalog {
            override fun active() = PublishedBattleCatalog("hgss-battle-v2", rules)

            override fun get(version: String) = active().also { require(version == it.version) }
        }
    private val wild =
        object : WildCatalog {
            override fun active(): PublishedWildCatalog = error("Server-owned dex metadata must avoid wild catalog lookups")

            override fun get(version: String): PublishedWildCatalog = active()
        }
    private val learning = MoveLearningService(catalogs, wild)

    private fun turns() = BattleTurnService(catalogs, learning, HgssCombatService(), OpponentMoveSelectionService(HgssCombatService()))

    @Test
    fun `real sandstorm move consumes PP and damages only the nonimmune side`() {
        val state = battle()
        val events = turns().turn(state, 0, Random(0))
        val current = requireNotNull(state.battle)
        val player = requireNotNull(state.activePokemon())
        assertEquals("sandstorm", requireNotNull(current.weather).kind)
        assertEquals(4, requireNotNull(current.weather).remainingTurns)
        assertEquals(9, player.moves[0].pp)
        assertEquals(160, player.hp)
        assertEquals(150, current.wild.hp)
        assertEquals(listOf("opponent"), events.filter { it.kind == "weather-damage" }.map { it.side })
        assertTrue(events.any { it.kind == "weather-start" })
    }

    @Test
    fun `weather survives codec reconstruction and expires before fifth residual damage`() {
        var state = battle()
        turns().turn(state, 0, Random(1))
        for (remaining in 3 downTo 1) {
            state = codec.decode(codec.encode(state))
            turns().turn(state, 1, Random(remaining.toLong()))
            val current = requireNotNull(state.battle)
            assertEquals(remaining, requireNotNull(current.weather).remainingTurns)
        }
        val beforeExpiry = requireNotNull(state.battle).wild.hp
        state = codec.decode(codec.encode(state))
        val events = turns().turn(state, 1, Random(4))
        val current = requireNotNull(state.battle)
        assertNull(current.weather)
        assertEquals(120, beforeExpiry)
        assertEquals(beforeExpiry, current.wild.hp)
        assertTrue(events.any { it.kind == "weather-end" })
        assertTrue(events.none { it.kind == "weather-damage" })
    }

    @Test
    fun `rejected slot preserves field and item counterturn advances it once without player PP`() {
        val state = battle()
        turns().turn(state, 0, Random(2))
        val before = codec.copy(state)
        assertThrows(ResponseStatusException::class.java) { turns().turn(state, 99, Random(2)) }
        assertEquals(before, state)
        val events = turns().turn(state, null, Random(2))
        val current = requireNotNull(state.battle)
        val player = requireNotNull(state.activePokemon())
        assertEquals(3, requireNotNull(current.weather).remainingTurns)
        assertEquals(9, player.moves[0].pp)
        assertEquals(140, current.wild.hp)
        assertEquals(1, events.count { it.kind == "weather-tick" })
    }

    private fun battle(): GameSaveState {
        val player = pokemon(27, "Sandshrew", listOf(201, 28))
        val foe = pokemon(1, "Bulbasaur", listOf(45))
        return GameSaveState(
            activeID = player.id,
            pokemon = mutableListOf(player),
            battle = SaveBattle(wild = foe, rulesVersion = catalogs.active().version),
        )
    }

    private fun pokemon(
        dex: Int,
        species: String,
        moves: List<Int>,
    ): SavePokemon {
        val learnset = rules.species(dex).learnset
        check(moves.all { id -> learnset.any { it.moveId == id && it.level <= 37 } })
        return SavePokemon(
            id = UUID.randomUUID().toString(),
            hp = 160,
            progression = SaveProgression(profile = SaveProfile(species, 37, 3700)),
            moves = moves.map { learning.learnedMove(rules.move(it)) }.toMutableList(),
            serverStats = SaveIndividualStats("fixture", dex, MutableList(6) { 31 }, "Hardy", mutableListOf(160, 80, 80, 80, 80, 80), 255),
        )
    }
}
