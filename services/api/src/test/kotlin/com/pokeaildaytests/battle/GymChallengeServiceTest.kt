package com.pokeaildaytests.battle

import com.pokeailday.battle.application.HgssCombatService
import com.pokeailday.battle.application.OpponentMoveSelectionService
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.BattleCatalogRules
import com.pokeailday.catalog.api.PublishedBattleCatalog
import com.pokeailday.catalog.api.PublishedWildCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.catalog.api.WildRules
import com.pokeailday.gamesync.application.BattleTurnService
import com.pokeailday.gamesync.application.GymChallengeService
import com.pokeailday.gamesync.application.MoveLearningService
import com.pokeailday.gamesync.application.PokemonStats
import com.pokeailday.gamesync.domain.GymProgressPolicy
import com.pokeailday.gamesync.domain.KantoGymCatalog
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveBadge
import com.pokeailday.gamesync.domain.snapshot.SaveGymProgress
import com.pokeailday.gamesync.domain.snapshot.SaveIndividualStats
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.domain.snapshot.SaveWeather
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.json.JsonMapper
import tools.jackson.module.kotlin.KotlinModule
import java.util.Random
import java.util.UUID

class GymChallengeServiceTest {
    private val mapper = JsonMapper.builder().addModule(KotlinModule.Builder().build()).build()
    private val battleRules = mapper.readValue(sqlJson("V6__hgss_battle_catalog.sql", "battle-policy"), BattleCatalogRules::class.java)
    private val wildRules = mapper.readValue(sqlJson("V2__wild_catalog.sql", "wild-pokemon"), WildRules::class.java)
    private val battles =
        object : BattleCatalog {
            override fun active() = PublishedBattleCatalog("hgss-battle-v1", battleRules)

            override fun get(version: String) = active().also { require(it.version == version) }
        }
    private val wild =
        object : WildCatalog {
            override fun active() = PublishedWildCatalog("hgss-wild-v1", wildRules)

            override fun get(version: String) = active().also { require(it.version == version) }
        }
    private val learning = MoveLearningService(battles, wild)
    private val engine = HgssCombatService()
    private val turns = BattleTurnService(battles, learning, engine, OpponentMoveSelectionService(engine))
    private val gyms = GymChallengeService(battles, wild, learning, turns)

    @Test
    fun `only the next gym can start and legacy badges cannot unlock it`() {
        val state = state()
        state.earnedGymBadges.addAll(KantoGymCatalog.gyms.map { SaveBadge(it.id, 1.0) })
        assertEquals(0, GymProgressPolicy.tier(state))
        assertThrows(ResponseStatusException::class.java) { gyms.start(state, "earth", Random(1)) }
        assertNull(state.battle)
        gyms.start(state, "boulder", Random(1))
        assertEquals("boulder", state.battle!!.gym!!.gymId)
        assertThrows(ResponseStatusException::class.java) { gyms.start(state, "boulder", Random(1)) }
        assertThrows(IllegalArgumentException::class.java) {
            GymProgressPolicy.tier(SaveGymProgress(clearedBadges = mutableListOf("cascade")))
        }
        assertThrows(IllegalArgumentException::class.java) {
            GymProgressPolicy.tier(SaveGymProgress(clearedBadges = mutableListOf("boulder", "boulder")))
        }
    }

    @Test
    fun `all eight Red Blue teams use legal supported HGSS moves and pinned stats`() {
        val expected =
            listOf(
                listOf(74 to 12, 95 to 14),
                listOf(120 to 18, 121 to 21),
                listOf(100 to 21, 25 to 18, 26 to 24),
                listOf(71 to 29, 114 to 24, 45 to 29),
                listOf(109 to 37, 89 to 39, 109 to 37, 110 to 43),
                listOf(64 to 38, 122 to 37, 49 to 38, 65 to 43),
                listOf(58 to 42, 77 to 40, 78 to 42, 59 to 47),
                listOf(111 to 45, 51 to 42, 31 to 44, 34 to 45, 112 to 50),
            )
        for ((index, gym) in KantoGymCatalog.gyms.withIndex()) {
            val state = state()
            val cleared =
                KantoGymCatalog.gyms
                    .take(index)
                    .map { it.id }
                    .toMutableList()
            state.gymProgress = SaveGymProgress(clearedBadges = cleared)
            gyms.start(state, gym.id, Random(2))
            val battle = state.battle!!
            val opponents = listOf(battle.wild) + battle.gym!!.remainingOpponents
            assertEquals(expected[index], opponents.map { it.serverStats!!.dexNumber to it.level() })
            assertEquals(opponents.size, battle.gym!!.opponentCount)
            assertEquals(opponents.size, opponents.map { it.id }.distinct().size)
            for (opponent in opponents) {
                val dex = opponent.serverStats!!.dexNumber
                val legal =
                    battleRules
                        .species(dex)
                        .learnset
                        .filter { it.level <= opponent.level() }
                        .map { it.moveId }
                assertTrue(opponent.moves.size in 1..4)
                assertTrue(opponent.moves.all { it.moveId in legal && it.supported == true && it.pp == it.maxPP })
                assertTrue(opponent.moves.any { it.damageClass != "status" })
                assertEquals(MutableList(6) { 15 }, opponent.serverStats!!.ivs)
                assertEquals("hgss-battle-v1", battle.rulesVersion)
                assertEquals("hgss-wild-v1", opponent.serverStats!!.catalogVersion)
            }
        }
    }

    @Test
    fun `actual battle turns advance opponents and grant the badge only on final victory`() {
        val state = state()
        gyms.start(state, "boulder", Random(3))
        val first = state.battle!!.wild.id
        val firstEvents = gyms.strike(state, 0, Random(3))
        assertTrue(firstEvents.any { it.kind == "faint" && it.side == "opponent" })
        assertNotEquals(first, state.battle!!.wild.id)
        assertEquals(0, GymProgressPolicy.tier(state))
        assertTrue(state.earnedGymBadges.isEmpty())
        val finalEvents = gyms.strike(state, 0, Random(3))
        assertTrue(finalEvents.any { it.kind == "faint" && it.side == "opponent" })
        assertNull(state.battle)
        assertEquals(listOf("boulder"), state.gymProgress!!.clearedBadges)
        assertEquals(listOf("boulder"), state.earnedGymBadges.map { it.badge })
        assertThrows(ResponseStatusException::class.java) { gyms.start(state, "boulder", Random(3)) }
        assertThrows(ResponseStatusException::class.java) { gyms.afterTurn(state, emptyList()) }
        gyms.start(state, "cascade", Random(3))
        assertEquals("cascade", state.battle!!.gym!!.gymId)
    }

    @Test
    fun `forced replacement does not grant an extra attack but voluntary switching consumes a turn`() {
        val state = state()
        state.pokemon.add(member())
        state.pokemon.add(member())
        gyms.start(state, "boulder", Random(4))
        val battle = state.battle!!
        battle.weather = SaveWeather("sun", 3)
        state.activePokemon()!!.hp = 0
        gyms.afterTurn(state, emptyList())
        assertTrue(battle.gym!!.awaitingSwitch)
        assertThrows(ResponseStatusException::class.java) { gyms.strike(state, 0, Random(4)) }
        val pp = battle.wild.moves.sumOf { it.pp }
        battle.playerStages = mutableMapOf("attack" to 4)
        battle.playerConditions = mutableMapOf("confusion" to 2, "sleep" to 2)
        val forcedEvents = gyms.switchPokemon(state, state.pokemon[1].id, Random(4))
        assertTrue(forcedEvents.isEmpty())
        assertEquals(pp, battle.wild.moves.sumOf { it.pp })
        assertEquals(3, battle.weather!!.remainingTurns)
        assertTrue(battle.playerStages!!.isEmpty())
        assertTrue(battle.playerConditions!!.isEmpty())
        assertFalse(battle.gym!!.awaitingSwitch)
        val voluntaryEvents = gyms.switchPokemon(state, state.pokemon[2].id, Random(4))
        assertTrue(voluntaryEvents.isNotEmpty())
        assertEquals(pp - 1, battle.wild.moves.sumOf { it.pp })
        assertEquals(2, battle.weather!!.remainingTurns)
        assertThrows(ResponseStatusException::class.java) { gyms.switchPokemon(state, state.pokemon[0].id, Random(4)) }
    }

    @Test
    fun `all party fainted loses even when the last opponent also fainted and forfeit grants no reward`() {
        val state = state()
        gyms.start(state, "boulder", Random(5))
        val challenge = state.battle!!.gym!!
        challenge.remainingOpponents.clear()
        state.battle!!.wild.hp = 0
        state.pokemon.forEach { it.hp = 0 }
        gyms.afterTurn(state, emptyList())
        assertNull(state.battle)
        assertEquals(0, GymProgressPolicy.tier(state))
        assertTrue(state.earnedGymBadges.isEmpty())
        state.pokemon[0].hp = state.pokemon[0].maximumHP()
        gyms.start(state, "boulder", Random(5))
        val money = state.money
        gyms.forfeit(state)
        assertNull(state.battle)
        assertEquals(money, state.money)
        assertEquals(0, GymProgressPolicy.tier(state))
        assertThrows(ResponseStatusException::class.java) { gyms.forfeit(state) }
    }

    @Test
    fun `Abra with only Teleport can struggle in a gym without consuming Teleport PP or escaping`() {
        val abra = member(dex = 63, level = 16, moveId = 100)
        abra.moves[0].pp = 5
        val state = GameSaveState(activeID = abra.id, pokemon = mutableListOf(abra, member()))
        gyms.start(state, "boulder", Random(6))
        val battle = requireNotNull(state.battle)
        val opponentPP = battle.wild.moves.sumOf { it.pp }
        assertThrows(ResponseStatusException::class.java) { gyms.strike(state, 0, Random(6)) }
        assertEquals(5, abra.moves[0].pp)
        assertEquals(opponentPP, battle.wild.moves.sumOf { it.pp })
        val events = gyms.strike(state, -1, Random(6))
        assertTrue(events.any { it.kind == "move" && it.side == "player" && it.move == "Struggle" })
        assertEquals(5, abra.moves[0].pp)
        assertNotNull(state.battle)
        assertNotNull(state.battle!!.gym)
        assertFalse(state.message.contains("도망"))

        val wildAbra = member(dex = 63, level = 16, moveId = 100)
        val wildState = GameSaveState(activeID = wildAbra.id, pokemon = mutableListOf(wildAbra))
        gyms.start(wildState, "boulder", Random(6))
        wildState.battle!!.gym = null
        assertThrows(ResponseStatusException::class.java) { turns.turn(wildState, -1, Random(6)) }
    }

    @Test
    fun `defeating an intermediate opponent still applies weather and poison before the replacement arrives`() {
        val state = state()
        gyms.start(state, "boulder", Random(7))
        val battle = requireNotNull(state.battle)
        val player = requireNotNull(state.activePokemon())
        val maximumHP = player.maximumHP()
        player.status = "poison"
        battle.weather = SaveWeather("hail", 5)
        val events = gyms.strike(state, 0, Random(7))
        assertEquals(95, battle.wild.serverStats!!.dexNumber)
        assertEquals(battle.wild.maximumHP(), battle.wild.hp)
        assertEquals(4, battle.weather!!.remainingTurns)
        assertEquals(maximumHP - maximumHP / 16 - maximumHP / 8, player.hp)
        assertEquals(1, events.count { it.kind == "weather-damage" && it.side == "player" })
        assertTrue(events.any { it.kind == "status" && it.side == "player" && it.hpAfter < it.hpBefore })
        val beforeFinalKO = player.hp
        val finalEvents = gyms.strike(state, 0, Random(7))
        assertNull(state.battle)
        assertEquals(1, GymProgressPolicy.tier(state))
        assertEquals(beforeFinalKO, player.hp)
        assertEquals(4, battle.weather!!.remainingTurns)
        assertFalse(finalEvents.any { it.kind.startsWith("weather-") })
    }

    @Test
    fun `weather continues after an active faint only while that team has a living reserve`() {
        for (hasReserve in listOf(false, true)) {
            val player = member(moveId = 45)
            val party = mutableListOf(player)
            if (hasReserve) party.add(member())
            val state = GameSaveState(activeID = player.id, pokemon = party)
            gyms.start(state, "boulder", Random(8))
            val battle = requireNotNull(state.battle)
            val foe = battle.wild
            assertTrue(battleRules.species(74).learnset.any { it.moveId == 111 && it.level <= foe.level() })
            foe.moves = mutableListOf(learning.learnedMove(battleRules.move(111)))
            val foeBefore = foe.hp
            player.hp = 1
            battle.weather = SaveWeather("hail", 5)
            val events = gyms.strike(state, 0, Random(8))
            assertEquals(0, player.hp)
            val damageSides = events.filter { it.kind == "weather-damage" }.map { it.side }
            if (hasReserve) {
                assertEquals(listOf("player", "opponent"), damageSides)
                assertEquals(foeBefore - maxOf(1, foe.maximumHP() / 16), foe.hp)
                assertTrue(state.battle!!.gym!!.awaitingSwitch)
            } else {
                assertEquals(listOf("player"), damageSides)
                assertEquals(foeBefore, foe.hp)
                assertNull(state.battle)
            }
            assertEquals(0, GymProgressPolicy.tier(state))
        }
    }

    private fun state(): GameSaveState {
        val member = member()
        return GameSaveState(activeID = member.id, pokemon = mutableListOf(member))
    }

    private fun member(
        dex: Int = 1,
        level: Int = 100,
        moveId: Int = 75,
    ): SavePokemon {
        val species = wildRules.species.first { it.dexNumber == dex }
        val nature = wildRules.natures.first { it.increasedStat == it.decreasedStat }
        val ivs = MutableList(6) { 31 }
        val stats = PokemonStats.calculate(species.baseStats, ivs, level, nature)
        val member =
            SavePokemon(
                id = UUID.randomUUID().toString(),
                hp = stats[0],
                progression = SaveProgression(profile = SaveProfile(species.name, level)),
                serverStats = SaveIndividualStats("hgss-wild-v1", dex, ivs, nature.name, stats.toMutableList(), species.captureRate),
            )
        learning.adopt(member)
        assertTrue(battleRules.species(dex).learnset.any { it.moveId == moveId && it.level <= member.level() })
        member.moves = mutableListOf(learning.learnedMove(battleRules.move(moveId)))
        return member
    }

    private fun sqlJson(
        filename: String,
        category: String,
    ): String =
        requireNotNull(javaClass.getResourceAsStream("/migrations/$filename"))
            .bufferedReader()
            .use { it.readText() }
            .substringAfter("'$category', '")
            .substringBefore("'::jsonb")
            .replace("''", "'")
}
