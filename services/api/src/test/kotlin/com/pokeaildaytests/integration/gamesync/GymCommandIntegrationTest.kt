package com.pokeaildaytests.integration.gamesync

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.GameCommandConflict
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.gamesync.application.GameSaveApplicationService
import com.pokeailday.gamesync.application.MoveLearningService
import com.pokeailday.gamesync.application.PokemonStats
import com.pokeailday.gamesync.domain.KantoGymCatalog
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveBadge
import com.pokeailday.gamesync.domain.snapshot.SaveBattle
import com.pokeailday.gamesync.domain.snapshot.SaveGymProgress
import com.pokeailday.gamesync.domain.snapshot.SaveIndividualStats
import com.pokeailday.gamesync.domain.snapshot.SaveInventory
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import com.pokeaildaytests.support.seedAccount
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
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
class GymCommandIntegrationTest
    @Autowired
    constructor(
        private val commands: GameCommandService,
        private val learning: MoveLearningService,
        private val battleCatalog: BattleCatalog,
        private val wildCatalog: WildCatalog,
        private val codec: GameSnapshotCodec,
        private val saves: GameSaveRepository,
        private val writes: GameSaveApplicationService,
        private val dsl: DSLContext,
    ) {
        @Test
        fun `legacy display badges cannot skip Brock unlock the shop or forge server progression`() {
            val owner = dsl.seedAccount()
            val initial = baseline()
            initial.earnedGymBadges = KantoGymCatalog.gyms.map { SaveBadge(it.id, 0.0) }.toMutableList()
            seed(owner, initial)
            assertThrows(ResponseStatusException::class.java) {
                commands.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "startGym", "earth"))
            }
            assertThrows(ResponseStatusException::class.java) {
                commands.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "purchase", "ultraBall"))
            }
            val forgeries: List<(GameSaveState) -> Unit> =
                listOf(
                    { it.gymProgress = SaveGymProgress(clearedBadges = mutableListOf("boulder")) },
                    { it.caughtSpecies.add(151) },
                    { it.legendaryEncounterCount = 39 },
                )
            for (forge in forgeries) {
                val forged = codec.copy(initial)
                forge(forged)
                assertThrows(ResponseStatusException::class.java) { writes.put(owner, SaveWriteRequest(1, 1, forged)) }
            }
            assertEquals(1L, requireNotNull(saves.find(owner)).version)
            val started = commands.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "startGym", "boulder"))
            assertEquals("boulder", requireNotNull(started.state.battle?.gym).gymId)
            assertNull(started.state.gymProgress)
        }

        @Test
        fun `all eight legal trainer teams award exactly their next badge without special rewards`() {
            val owner = UUID.randomUUID()
            seed(owner, baseline())
            var current = requireNotNull(saves.find(owner))
            for ((index, gym) in KantoGymCatalog.gyms.withIndex()) {
                current = recoverBetweenGyms(owner, current)
                current = issue(owner, current, "startGym", gym.id)
                val challenge = requireNotNull(current.state.battle?.gym)
                assertEquals(gym.id, challenge.gymId)
                assertEquals(gym.team.size, challenge.opponentCount)
                var turns = 0
                while (current.state.battle != null) {
                    check(turns++ < 100) { "Gym ${gym.id} did not resolve within 100 legal turns" }
                    val active = requireNotNull(current.state.activePokemon())
                    assertTrue(active.hp > 0, "Level100 Blastoise fainted during ${gym.id}")
                    current =
                        when {
                            active.hp < active.maximumHP() / 2 -> {
                                issue(owner, current, "useItem", "maxPotion")
                            }

                            active.status != null -> {
                                issue(owner, current, "useItem", "fullHeal")
                            }

                            else -> {
                                val slot = active.moves.indexOfFirst { it.pp > 0 }
                                check(slot >= 0) { "Gym ${gym.id} exhausted all four legal techniques" }
                                issue(owner, current, "strike", slot.toString())
                            }
                        }
                }
                val cleared = requireNotNull(current.state.gymProgress).clearedBadges
                assertEquals(KantoGymCatalog.gyms.take(index + 1).map { it.id }, cleared)
                assertEquals(index + 1, current.state.earnedGymBadges.size)
                assertEquals(3000, current.state.money)
                assertFalse(current.state.pokemon.any { it.serverStats?.dexNumber == 151 })
                assertNull(current.state.pendingCapturedPokemon)
                assertThrows(ResponseStatusException::class.java) { issue(owner, current, "startGym", gym.id) }
            }
            assertEquals(8, requireNotNull(current.state.gymProgress).clearedBadges.size)
            assertThrows(ResponseStatusException::class.java) { issue(owner, current, "startGym", "boulder") }
        }

        @Test
        fun `eight concurrent final knockout retries commit one badge version and receipt`() {
            val owner = UUID.randomUUID()
            seed(owner, baseline())
            var current = issue(owner, requireNotNull(saves.find(owner)), "startGym", "boulder")
            current = issue(owner, current, "strike", "0")
            val finalState = codec.copy(current.state)
            val battle = requireNotNull(finalState.battle)
            assertEquals(95, requireNotNull(battle.wild.serverStats).dexNumber)
            assertTrue(requireNotNull(battle.gym).remainingOpponents.isEmpty())
            battle.wild.hp = 1
            replaceState(owner, finalState)
            val request = GameCommandRequest(UUID.randomUUID(), current.version, "strike", "0")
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
                val first = results.first()
                assertTrue(results.all { it == first })
                assertEquals(listOf("boulder"), requireNotNull(first.state.gymProgress).clearedBadges)
                assertEquals(1, first.state.earnedGymBadges.size)
                assertNull(first.state.battle)
                val stored = requireNotNull(saves.find(owner))
                assertEquals(current.version + 1, stored.version)
                assertEquals(first.state, stored.state)
                assertEquals(1, receiptCount(owner, request.commandId))
            }
        }

        @Test
        fun `concurrent encounter requests issue one guaranteed unlocked legendary without duplicating progress`() {
            val owner = UUID.randomUUID()
            val initial = baseline()
            val cleared = KantoGymCatalog.gyms.take(7).map { it.id }
            initial.gymProgress = SaveGymProgress(clearedBadges = cleared.toMutableList())
            initial.encounterXP = 75
            initial.legendaryEncounterCount = 39
            seed(owner, initial)
            val gate = CountDownLatch(1)
            Executors.newFixedThreadPool(2).use { executor ->
                val futures =
                    (1..2).map {
                        executor.submit<Any> {
                            check(gate.await(10, TimeUnit.SECONDS))
                            try {
                                commands.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "encounter"))
                            } catch (failure: GameCommandConflict) {
                                failure
                            }
                        }
                    }
                gate.countDown()
                val results = futures.map { it.get(30, TimeUnit.SECONDS) }
                assertEquals(1, results.count { it is GameSaveResponse })
                assertEquals(1, results.count { it is GameCommandConflict })
            }
            val stored = requireNotNull(saves.find(owner))
            assertEquals(2L, stored.version)
            assertEquals(0, stored.state.legendaryEncounterCount)
            assertEquals(0, stored.state.encounterXP)
            val encounter = requireNotNull(stored.state.pendingEncounter)
            assertTrue(requireNotNull(encounter.pokemon.serverStats).dexNumber in setOf(144, 145, 146))
            assertTrue(encounter.pokemon.level() >= 50)
            assertEquals(listOf(9), stored.state.caughtSpecies)
        }

        @Test
        fun `forbidden gym actions and forged opponent queues roll back while forfeiture permits retry`() {
            val owner = dsl.seedAccount()
            seed(owner, baseline())
            val current = issue(owner, requireNotNull(saves.find(owner)), "startGym", "boulder")
            val activeId = UUID.fromString(current.state.activeID)
            val actions =
                listOf(
                    "capture" to "pokeBall",
                    "runAway" to null,
                    "purchase" to "pokeBall",
                    "refreshLearning" to null,
                    "learnMove" to "352",
                    "acceptEvolution" to null,
                    "cancelEvolution" to null,
                    "rest" to null,
                )
            for ((action, item) in actions) {
                val request = GameCommandRequest(UUID.randomUUID(), current.version, action, item, activeId, 0)
                assertThrows(ResponseStatusException::class.java) { commands.execute(owner, request) }
                val unchanged = requireNotNull(saves.find(owner))
                assertEquals(current.version, unchanged.version)
                assertEquals(current.state, unchanged.state)
                assertEquals(0, receiptCount(owner, request.commandId))
            }
            val foreignSwitch =
                GameCommandRequest(UUID.randomUUID(), current.version, "switchGym", pokemonId = UUID.randomUUID())
            assertThrows(ResponseStatusException::class.java) { commands.execute(owner, foreignSwitch) }
            val forged = codec.copy(current.state)
            val challenge = requireNotNull(forged.battle?.gym)
            challenge.remainingOpponents.first().hp -= 1
            codec.validate(forged)
            assertThrows(ResponseStatusException::class.java) {
                writes.put(owner, SaveWriteRequest(current.version, 1, forged))
            }
            val unchanged = requireNotNull(saves.find(owner))
            assertEquals(current.version, unchanged.version)
            assertEquals(current.state, unchanged.state)
            val forfeited = issue(owner, current, "forfeitGym")
            assertNull(forfeited.state.battle)
            assertNull(forfeited.state.gymProgress)
            assertTrue(forfeited.state.earnedGymBadges.isEmpty())
            assertThrows(ResponseStatusException::class.java) { issue(owner, forfeited, "startGym", "cascade") }
            val retry = issue(owner, forfeited, "startGym", "boulder")
            assertEquals("boulder", requireNotNull(retry.state.battle?.gym).gymId)
        }

        @Test
        fun `taking over a gym fences old device commands even with the latest save version`() {
            val owner = UUID.randomUUID()
            val deviceA = UUID.randomUUID()
            val deviceB = UUID.randomUUID()
            val initial = baseline()
            initial.activitySyncVersion = 1
            seed(owner, initial)
            val started =
                commands.execute(
                    owner,
                    GameCommandRequest(UUID.randomUUID(), 1, "startGym", "boulder"),
                    deviceA,
                )
            assertEquals(deviceA.toString(), started.state.battleControlDeviceId)
            val generationA = started.state.battleControlGeneration
            val continued =
                commands.execute(
                    owner,
                    GameCommandRequest(UUID.randomUUID(), started.version, "takeControl"),
                    deviceB,
                )
            assertEquals(generationA + 1, continued.state.battleControlGeneration)
            assertEquals(deviceB.toString(), continued.state.battleControlDeviceId)
            val activeId = UUID.fromString(continued.state.activeID)
            for (action in listOf("strike", "switchGym", "forfeitGym")) {
                val request =
                    GameCommandRequest(
                        UUID.randomUUID(),
                        continued.version,
                        action,
                        item = if (action == "strike") "0" else null,
                        pokemonId = if (action == "switchGym") activeId else null,
                        controlGeneration = generationA,
                    )
                assertThrows(GameCommandConflict::class.java) { commands.execute(owner, request, deviceA) }
                val unchanged = requireNotNull(saves.find(owner))
                assertEquals(continued.version, unchanged.version)
                assertEquals(continued.state, unchanged.state)
                assertEquals(0, receiptCount(owner, request.commandId))
            }
            val forfeited =
                commands.execute(
                    owner,
                    GameCommandRequest(
                        UUID.randomUUID(),
                        continued.version,
                        "forfeitGym",
                        controlGeneration = continued.state.battleControlGeneration,
                    ),
                    deviceB,
                )
            assertEquals(continued.version + 1, forfeited.version)
            assertNull(forfeited.state.battle)
            assertNull(forfeited.state.gymProgress)
            assertNull(forfeited.state.battleControlDeviceId)
            assertTrue(forfeited.state.earnedGymBadges.isEmpty())
        }

        @Test
        fun `a guaranteed full party capture records history even after the pending Pokemon is released`() {
            val owner = UUID.randomUUID()
            val initial = baseline()
            initial.pokemon.addAll((1..5).map { baseline().pokemon.single() })
            initial.inventory.stacks["pokeBall"] = 1
            val catalog = wildCatalog.active()
            val species = catalog.rules.species.single { it.dexNumber == 19 }
            val nature = catalog.rules.natures.first { it.increasedStat == it.decreasedStat }
            val ivs = MutableList(6) { 15 }
            val stats = PokemonStats.calculate(species.baseStats, ivs, 10, nature)
            val target =
                SavePokemon(
                    id = UUID.randomUUID().toString().uppercase(),
                    hp = 1,
                    progression = SaveProgression(profile = SaveProfile(species.name, 10)),
                    serverStats =
                        SaveIndividualStats(
                            catalog.version,
                            species.dexNumber,
                            ivs,
                            nature.name,
                            stats.toMutableList(),
                            species.captureRate,
                        ),
                    status = "sleep",
                )
            learning.adopt(target, battleCatalog.active())
            assertEquals(255, species.captureRate)
            assertEquals(65536, PokemonStats.captureThreshold(1, stats[0], species.captureRate, 10, "sleep"))
            initial.battle = SaveBattle(wild = target, rulesVersion = battleCatalog.active().version)
            seed(owner, initial)
            val request = GameCommandRequest(UUID.randomUUID(), 1, "capture", "pokeBall")
            val captured = commands.execute(owner, request)
            val pending = requireNotNull(captured.state.pendingCapturedPokemon)
            assertEquals(19, requireNotNull(pending.serverStats).dexNumber)
            assertEquals(6, captured.state.pokemon.size)
            assertEquals(1, captured.state.caughtSpecies.count { it == 19 })
            assertEquals(0, captured.state.inventory.stacks["pokeBall"] ?: 0)
            assertNull(captured.state.battle)
            assertEquals(captured, commands.execute(owner, request))
            val released =
                commands.execute(
                    owner,
                    GameCommandRequest(UUID.randomUUID(), captured.version, "release", pokemonId = UUID.fromString(pending.id)),
                )
            assertNull(released.state.pendingCapturedPokemon)
            assertEquals(6, released.state.pokemon.size)
            assertFalse(released.state.pokemon.any { it.serverStats?.dexNumber == 19 })
            assertEquals(1, released.state.caughtSpecies.count { it == 19 })
            val stored = requireNotNull(saves.find(owner))
            assertEquals(released.state, stored.state)
        }

        private fun recoverBetweenGyms(
            owner: UUID,
            previous: GameSaveResponse,
        ): GameSaveResponse {
            var current = previous
            var active = requireNotNull(current.state.activePokemon())
            if (active.status != null) current = issue(owner, current, "useItem", "fullHeal")
            active = requireNotNull(current.state.activePokemon())
            if (active.hp < active.maximumHP()) current = issue(owner, current, "useItem", "maxPotion")
            for (slot in active.moves.indices) {
                val move = requireNotNull(current.state.activePokemon()).moves[slot]
                if (move.pp < move.maxPP) {
                    current =
                        commands.execute(
                            owner,
                            GameCommandRequest(UUID.randomUUID(), current.version, "useItem", "maxEther", moveSlot = slot),
                        )
                }
            }
            return current
        }

        private fun baseline(): GameSaveState {
            val wild = wildCatalog.active()
            val species = wild.rules.species.single { it.dexNumber == 9 }
            val nature = wild.rules.natures.first { it.increasedStat == it.decreasedStat }
            val ivs = MutableList(6) { 31 }
            val stats = PokemonStats.calculate(species.baseStats, ivs, 100, nature)
            val member =
                SavePokemon(
                    id = UUID.randomUUID().toString().uppercase(),
                    hp = stats[0],
                    progression = SaveProgression(profile = SaveProfile(species.name, 100, 10000)),
                    serverStats =
                        SaveIndividualStats(
                            wild.version,
                            species.dexNumber,
                            ivs,
                            nature.name,
                            stats.toMutableList(),
                            species.captureRate,
                        ),
                )
            val battle = battleCatalog.active()
            learning.adopt(member, battle)
            val legal =
                battle.rules
                    .species(9)
                    .learnset
                    .filter { it.level <= 100 }
                    .map { it.moveId }
                    .toSet()
            val moveIds = listOf(352, 55, 56, 401)
            assertTrue(moveIds.all { it in legal && battle.rules.move(it).supported })
            member.moves = moveIds.map { learning.learnedMove(battle.rules.move(it)) }.toMutableList()
            return GameSaveState(
                activeID = member.id,
                pokemon = mutableListOf(member),
                money = 3000,
                inventory = SaveInventory(linkedMapOf("maxPotion" to 100, "fullHeal" to 100, "maxEther" to 100)),
                serverAuthority = true,
            )
        }

        private fun issue(
            owner: UUID,
            current: GameSaveResponse,
            action: String,
            item: String? = null,
        ): GameSaveResponse = commands.execute(owner, GameCommandRequest(UUID.randomUUID(), current.version, action, item))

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

        private fun replaceState(
            owner: UUID,
            state: GameSaveState,
        ) {
            codec.validate(state)
            dsl
                .update(table(name("game_saves")))
                .set(field(name("state"), SQLDataType.JSONB), JSONB.valueOf(codec.encode(state)))
                .where(field(name("user_id"), SQLDataType.UUID).eq(owner))
                .execute()
        }

        private fun receiptCount(
            owner: UUID,
            command: UUID,
        ): Int =
            dsl
                .selectCount()
                .from(table(name("game_command_receipts")))
                .where(
                    field(name("owner_id"), SQLDataType.UUID)
                        .eq(owner)
                        .and(field(name("command_id"), SQLDataType.UUID).eq(command)),
                ).fetchOne(0, Int::class.java)!!

        companion object {
            @Container
            @JvmStatic
            val postgres = PostgreSQLContainer("postgres:18-alpine")

            @DynamicPropertySource
            @JvmStatic
            fun database(registry: DynamicPropertyRegistry) {
                registry.add("spring.datasource.url", postgres::getJdbcUrl)
                registry.add("spring.datasource.username", postgres::getUsername)
                registry.add("spring.datasource.password", postgres::getPassword)
            }
        }
    }
