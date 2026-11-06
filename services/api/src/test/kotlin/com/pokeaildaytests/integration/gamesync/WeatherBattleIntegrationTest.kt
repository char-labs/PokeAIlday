package com.pokeaildaytests.integration.gamesync

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.gamesync.application.MoveLearningService
import com.pokeailday.gamesync.application.PokemonStats
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveBattle
import com.pokeailday.gamesync.domain.snapshot.SaveIndividualStats
import com.pokeailday.gamesync.domain.snapshot.SaveInventory
import com.pokeailday.gamesync.domain.snapshot.SaveLearning
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.domain.snapshot.SaveWeather
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.web.server.ResponseStatusException
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(classes = [PokeAIldayApplication::class])
@ActiveProfiles("test")
class WeatherBattleIntegrationTest
    @Autowired
    constructor(
        private val commands: GameCommandService,
        private val learning: MoveLearningService,
        private val battleCatalog: BattleCatalog,
        private val wildCatalog: WildCatalog,
        private val codec: GameSnapshotCodec,
        private val saves: GameSaveRepository,
        private val dsl: DSLContext,
    ) {
        @Test
        fun `committed hail turn is replayed without ticking twice`() {
            val owner = UUID.randomUUID()
            val initial = hailBattle()
            seed(owner, initial)
            val request = GameCommandRequest(UUID.randomUUID(), 1, "strike", item = "0")
            val result = commands.execute(owner, request)
            val resultingBattle = requireNotNull(result.state.battle)
            assertEquals(4, requireNotNull(resultingBattle.weather).remainingTurns)
            assertEquals(initial.activePokemon()!!.hp - initial.activePokemon()!!.maximumHP() / 16, result.state.activePokemon()!!.hp)
            val originalFoe = requireNotNull(initial.battle).wild
            assertEquals(originalFoe.hp - originalFoe.maximumHP() / 16, resultingBattle.wild.hp)
            assertEquals(2, result.presentation!!.events.count { it.kind == "weather-damage" })
            assertEquals("hail", result.presentation!!.initialWeather!!.kind)
            assertEquals(result, commands.execute(owner, request))
            assertEquals(result.state, saves.find(owner)!!.state)
        }

        @Test
        fun `concurrent duplicate commands produce a single weather tick and receipt`() {
            val owner = UUID.randomUUID()
            seed(owner, hailBattle())
            val request = GameCommandRequest(UUID.randomUUID(), 1, "strike", item = "0")
            val gate = CountDownLatch(1)
            Executors.newFixedThreadPool(8).use { executor ->
                val futures =
                    (1..8).map {
                        executor.submit<GameSaveResponse> {
                            check(gate.await(10, TimeUnit.SECONDS))
                            commands.execute(owner, request)
                        }
                    }
                gate.countDown()
                val results = futures.map { it.get(30, TimeUnit.SECONDS) }
                assertTrue(results.all { it == results.first() })
                val stored = requireNotNull(saves.find(owner))
                assertEquals(2L, stored.version)
                val storedBattle = requireNotNull(stored.state.battle)
                assertEquals(4, requireNotNull(storedBattle.weather).remainingTurns)
            }
        }

        @Test
        fun `rejected move rolls back without advancing weather then potion consumes one turn`() {
            val owner = UUID.randomUUID()
            val initial = hailBattle()
            initial.activePokemon()!!.hp -= 10
            seed(owner, initial)
            assertThrows(ResponseStatusException::class.java) {
                commands.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "strike", item = "8"))
            }
            assertEquals(initial, saves.find(owner)!!.state)
            assertEquals(1L, saves.find(owner)!!.version)
            val result =
                commands.execute(
                    owner,
                    GameCommandRequest(UUID.randomUUID(), 1, "useItem", item = "potion", pokemonId = UUID.fromString(initial.activeID)),
                )
            val resultingBattle = requireNotNull(result.state.battle)
            assertEquals(4, requireNotNull(resultingBattle.weather).remainingTurns)
            assertEquals(0, result.state.inventory.stacks["potion"] ?: 0)
            val maximum = initial.activePokemon()!!.maximumHP()
            assertEquals(maximum - maximum / 16, result.state.activePokemon()!!.hp)
            assertTrue(result.presentation!!.events.any { it.kind == "recovery" })
            assertEquals(2, result.presentation!!.events.count { it.kind == "weather-damage" })
        }

        @Test
        fun `legacy learning promotes only compatible weather support without changing PP or queue`() {
            val owner = UUID.randomUUID()
            val old = battleCatalog.get("hgss-battle-v1")
            val sandshrew = pokemon(27, 100, 201, old.version)
            val articuno = pokemon(144, 100, 16, old.version)
            sandshrew.moves[0].pp = 0
            sandshrew.moves[0].preserveProperty("futureMove", "preserved")
            val pending = learning.learnedMove(old.rules.move(258)).also { it.pp = 3 }
            articuno.learning!!.pending.add(pending)
            val initial = GameSaveState(activeID = sandshrew.id, pokemon = mutableListOf(sandshrew, articuno))
            val processed = initial.pokemon.map { it.learning!!.processed.toList() }
            seed(owner, initial)
            val result = commands.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "refreshLearning"))
            val roster = result.state.pokemon
            assertTrue(roster.all { it.learning!!.catalogVersion == battleCatalog.active().version })
            assertEquals(processed, roster.map { it.learning!!.processed })
            val upgradedSandstorm = roster[0].moves[0]
            assertEquals(0, upgradedSandstorm.pp)
            assertEquals(true, upgradedSandstorm.supported)
            assertEquals("preserved", upgradedSandstorm.extraProperties()["futureMove"])
            val queued = requireNotNull(roster[1].learning).pending
            assertEquals(1, queued.size)
            val upgradedPending = queued[0]
            assertEquals(258, upgradedPending.moveId)
            assertEquals(3, upgradedPending.pp)
            assertEquals(pending.maxPP, upgradedPending.maxPP)
            assertEquals(true, upgradedPending.supported)
        }

        @Test
        fun `ongoing v1 battle keeps old support and codec retains optional weather`() {
            val state = hailBattle()
            state.battle!!.rulesVersion = "hgss-battle-v1"
            state.pokemon[0] = pokemon(27, 100, 201, "hgss-battle-v1")
            state.activeID = state.pokemon[0].id
            val before = codec.copy(state)
            learning.reconcile(state)
            assertEquals(before.battle!!.rulesVersion, state.battle!!.rulesVersion)
            assertEquals(before.pokemon[0].learning, state.pokemon[0].learning)
            assertEquals(before.pokemon[0].moves, state.pokemon[0].moves)
            assertEquals(before.pokemon[0].hp, state.pokemon[0].hp)
            assertNotNull(state.pokemon[0].ability)
            val descriptor = state.pokemon[0].ability
            learning.reconcile(state)
            assertEquals(descriptor, state.pokemon[0].ability)
            assertFalse(state.pokemon[0].moves[0].supported!!)
            assertEquals(state, codec.decode(codec.encode(state)))
            assertNotNull(codec.copy(state.battle!!).weather)
            state.battle!!.weather = null
            assertNull(codec.decode(codec.encode(state)).battle!!.weather)
        }

        private fun hailBattle(): GameSaveState {
            val player = pokemon(1, 10, 45)
            val foe = pokemon(19, 10, 39)
            return GameSaveState(
                activeID = player.id,
                pokemon = mutableListOf(player),
                inventory = SaveInventory(linkedMapOf("potion" to 1)),
                battle = SaveBattle(wild = foe, rulesVersion = "hgss-battle-v2", weather = SaveWeather("hail", 5)),
            )
        }

        private fun pokemon(
            dex: Int,
            level: Int,
            move: Int,
            battleVersion: String = "hgss-battle-v2",
        ): SavePokemon {
            val wild = wildCatalog.active()
            val species = wild.rules.species.first { it.dexNumber == dex }
            val nature = wild.rules.natures.first()
            val ivs = MutableList(6) { 31 }
            val stats = PokemonStats.calculate(species.baseStats, ivs, level, nature)
            val rules = battleCatalog.get(battleVersion).rules
            check(rules.species(dex).learnset.any { it.moveId == move && it.level <= level })
            return SavePokemon(
                id = UUID.randomUUID().toString().uppercase(),
                hp = stats[0],
                progression = SaveProgression(profile = SaveProfile(species.name, level, (level * 100).toLong())),
                moves = mutableListOf(learning.learnedMove(rules.move(move))),
                serverStats = SaveIndividualStats(wild.version, dex, ivs, nature.name, stats.toMutableList(), species.captureRate),
                learning =
                    SaveLearning(
                        battleVersion,
                        level,
                        dex,
                        rules
                            .species(dex)
                            .learnset
                            .filter { it.level <= level }
                            .map { it.moveId }
                            .distinct()
                            .toMutableList(),
                    ),
            )
        }

        private fun seed(
            owner: UUID,
            state: GameSaveState,
        ) {
            codec.validate(state)
            dsl
                .insertInto(table(name("game_saves")))
                .columns(
                    field(name("user_id"), SQLDataType.UUID),
                    field(name("version"), SQLDataType.BIGINT),
                    field(name("schema_version"), SQLDataType.INTEGER),
                    field(name("state"), SQLDataType.JSONB),
                ).values(owner, 1L, 1, JSONB.valueOf(codec.encode(state)))
                .execute()
        }

        companion object {
            @Container
            @JvmStatic
            val postgres = PostgreSQLContainer("postgres:18-alpine")

            @DynamicPropertySource
            @JvmStatic
            fun databaseProperties(registry: DynamicPropertyRegistry) {
                registry.add("spring.datasource.url", postgres::getJdbcUrl)
                registry.add("spring.datasource.username", postgres::getUsername)
                registry.add("spring.datasource.password", postgres::getPassword)
            }
        }
    }
