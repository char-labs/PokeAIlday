package com.pokeaildaytests.integration.gamesync

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.api.request.ActivityBatchRequest
import com.pokeailday.gamesync.api.request.ActivityRangeRequest
import com.pokeailday.gamesync.api.request.DesktopActivityRequest
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.application.ActivityService
import com.pokeailday.gamesync.application.DesktopActivityService
import com.pokeailday.gamesync.application.GameSaveApplicationService
import com.pokeailday.gamesync.domain.activity.DesktopActivityState
import com.pokeailday.gamesync.domain.activity.EncounterProgressPolicy
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveEncounter
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.infrastructure.DesktopActivityRepository
import com.pokeailday.gamesync.infrastructure.GameCommandReceiptStore
import com.pokeaildaytests.support.seedAccount
import org.jooq.DSLContext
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
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.server.ResponseStatusException
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.time.Instant
import java.time.ZoneOffset
import java.util.UUID
import java.util.concurrent.Callable
import java.util.concurrent.Executors

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(classes = [PokeAIldayApplication::class])
@ActiveProfiles("test")
class DesktopActivityIntegrationTest
    @Autowired
    constructor(
        private val desktop: DesktopActivityService,
        private val records: DesktopActivityRepository,
        private val activities: ActivityService,
        private val saves: GameSaveApplicationService,
        private val receipts: GameCommandReceiptStore,
        private val tx: TransactionTemplate,
        private val dsl: DSLContext,
        private val catalog: WildCatalog,
    ) {
        private fun seed(owner: UUID) {
            val pokemon =
                SavePokemon(
                    id = UUID.randomUUID().toString(),
                    hp = 30,
                    progression = SaveProgression(profile = SaveProfile("Bulbasaur", 15, 1599)),
                )
            dsl.seedAccount(owner)
            saves.put(owner, SaveWriteRequest(0, 1, GameSaveState(activeID = pokemon.id, pokemon = mutableListOf(pokemon))))
            activities.activate(owner)
        }

        private fun eligible(
            owner: UUID,
            device: UUID,
            xp: Int = 0,
        ) {
            val now = Instant.now()
            records.save(owner, DesktopActivityState(now.atOffset(ZoneOffset.UTC).toLocalDate(), xp, 45, now.minusSeconds(15), device))
        }

        @Test fun `desktop xp persists level evolution and replay concurrency grants once`() {
            val owner = UUID.randomUUID()
            val device = UUID.randomUUID()
            seed(owner)
            eligible(owner, device)
            val request = DesktopActivityRequest(UUID.randomUUID(), "chatgpt", 15)
            val result = desktop.submit(owner, device, request)
            assertEquals(
                1600,
                result.state.pokemon
                    .single()
                    .progression.profile.experience,
            )
            assertEquals(
                16,
                result.state.pokemon
                    .single()
                    .level(),
            )
            assertNotNull(
                result.state.pokemon
                    .single()
                    .progression.pendingEvolution,
            )
            assertEquals(0, result.state.encounterXP)
            Executors.newVirtualThreadPerTaskExecutor().use { pool ->
                assertEquals(
                    List(8) { result },
                    pool.invokeAll(List(8) { Callable { desktop.submit(owner, device, request) } }).map { it.get() },
                )
            }
            assertEquals(1, records.find(owner)!!.xp)
            assertEquals(result.state, saves.get(owner)!!.state)
            assertThrows(ResponseStatusException::class.java) { desktop.submit(owner, device, request.copy(activeSeconds = 16)) }
        }

        @Test fun `cap and token suppression share durable account state`() {
            val owner = UUID.randomUUID()
            val device = UUID.randomUUID()
            seed(owner)
            eligible(owner, device, 59)
            desktop.submit(owner, device, DesktopActivityRequest(UUID.randomUUID(), "claude-desktop", 15))
            assertEquals(60, records.find(owner)!!.xp)
            activities.submit(
                owner,
                ActivityBatchRequest(
                    UUID.randomUUID(),
                    null,
                    listOf(ActivityRangeRequest(UUID.randomUUID(), "a".repeat(64), 0, 1)),
                ),
            )
            assertNotNull(records.find(owner)!!.lastCliAt)
            assertNull(records.find(owner)!!.lastAt)
            val before =
                saves
                    .get(owner)!!
                    .state.pokemon
                    .single()
                    .progression.profile.experience
            desktop.submit(owner, device, DesktopActivityRequest(UUID.randomUUID(), "chatgpt", 30))
            assertEquals(
                before,
                saves
                    .get(owner)!!
                    .state.pokemon
                    .single()
                    .progression.profile.experience,
            )
        }

        @Test fun `rollback restores counters save and command receipt together`() {
            val owner = UUID.randomUUID()
            val device = UUID.randomUUID()
            seed(owner)
            eligible(owner, device)
            val before = saves.get(owner)!!
            val previous = records.find(owner)
            val request = DesktopActivityRequest(UUID.randomUUID(), "chatgpt", 15)
            assertThrows(IllegalStateException::class.java) {
                tx.executeWithoutResult {
                    desktop.submit(owner, device, request)
                    throw IllegalStateException("rollback")
                }
            }
            assertEquals(before, saves.get(owner))
            assertEquals(previous, records.find(owner))
            assertNull(receipts.find(owner, request.eventId))
        }

        @Test
        fun `desktop and parallel terminal credits coexist without duplicate xp and desktop resumes after cooldown`() {
            val owner = UUID.randomUUID()
            val device = UUID.randomUUID()
            seed(owner)
            eligible(owner, device)
            desktop.submit(owner, device, DesktopActivityRequest(UUID.randomUUID(), "chatgpt", 15))
            assertEquals(
                1600L,
                saves
                    .get(owner)!!
                    .state.pokemon
                    .single()
                    .progression.profile.experience,
            )
            val batches =
                listOf("b", "c").map { key ->
                    ActivityBatchRequest(
                        UUID.randomUUID(),
                        null,
                        listOf(ActivityRangeRequest(UUID.randomUUID(), key.repeat(64), 0, 103)),
                    )
                }
            Executors.newVirtualThreadPerTaskExecutor().use { pool ->
                pool.invokeAll(batches.map { batch -> Callable { activities.submit(owner, batch) } }).forEach { it.get() }
            }
            val afterCli = saves.get(owner)!!
            assertEquals(
                1602L,
                afterCli.state.pokemon
                    .single()
                    .progression.profile.experience,
            )
            desktop.submit(owner, device, DesktopActivityRequest(UUID.randomUUID(), "claude-desktop", 30))
            assertEquals(afterCli.state, saves.get(owner)!!.state)
            batches.forEach { activities.submit(owner, it) }
            assertEquals(afterCli.state, saves.get(owner)!!.state)
            val now = Instant.now()
            records.save(
                owner,
                records.find(owner)!!.copy(
                    lastCliAt = now.minusSeconds(121),
                    lastAt = now.minusSeconds(15),
                    seconds = 45,
                    device = device,
                ),
            )
            desktop.submit(owner, device, DesktopActivityRequest(UUID.randomUUID(), "chatgpt", 15))
            assertEquals(
                1603L,
                saves
                    .get(owner)!!
                    .state.pokemon
                    .single()
                    .progression.profile.experience,
            )
        }

        @Test
        fun `desktop 180 seconds spawns once even after daily growth cap and receipt replays same encounter`() {
            val owner = UUID.randomUUID()
            val device = UUID.randomUUID()
            seed(owner)
            val epoch = saves.get(owner)!!.state.encounterEpochId
            val now = Instant.now()
            records.save(
                owner,
                DesktopActivityState(
                    now.atOffset(ZoneOffset.UTC).toLocalDate(),
                    xp = 60,
                    lastAt = now.minusSeconds(30),
                    device = device,
                ),
            )
            for (index in 1..6) {
                records.save(owner, records.find(owner)!!.copy(lastAt = Instant.now().minusSeconds(30)))
                val request = DesktopActivityRequest(UUID.randomUUID(), "chatgpt", 30, epoch)
                val response = desktop.submit(owner, device, request)
                if (index < 6) assertNull(response.state.pendingEncounter) else assertNotNull(response.state.pendingEncounter)
                assertEquals(
                    1599L,
                    response.state.pokemon
                        .single()
                        .progression.profile.experience,
                )
                assertEquals(response, desktop.submit(owner, device, request))
            }
            assertEquals(0, saves.get(owner)!!.state.encounterProgressRemainder)
            val pending = saves.get(owner)!!.state.pendingEncounter
            desktop.submit(owner, device, DesktopActivityRequest(UUID.randomUUID(), "chatgpt", 30, epoch))
            assertEquals(pending, saves.get(owner)!!.state.pendingEncounter)
        }

        @Test
        fun `mixed CLI and desktop fractions reach one shared encounter threshold`() {
            val owner = UUID.randomUUID()
            val device = UUID.randomUUID()
            seed(owner)
            val epoch = saves.get(owner)!!.state.encounterEpochId
            activities.submit(
                owner,
                ActivityBatchRequest(
                    UUID.randomUUID(),
                    epoch,
                    listOf(ActivityRangeRequest(UUID.randomUUID(), "d".repeat(64), 0, 10)),
                ),
            )
            assertEquals(10, saves.get(owner)!!.state.encounterXP)
            for (seconds in listOf(30, 30, 30, 18)) {
                val now = Instant.now()
                records.save(
                    owner,
                    records.find(owner)!!.copy(
                        lastAt = now.minusSeconds(seconds.toLong()),
                        lastCliAt = now.minusSeconds(121),
                        device = device,
                    ),
                )
                desktop.submit(owner, device, DesktopActivityRequest(UUID.randomUUID(), "claude-desktop", seconds, epoch))
            }
            assertNotNull(saves.get(owner)!!.state.pendingEncounter)
        }

        @Test
        fun `progress gates cooldown stale epochs blocked states and preserves integer fractions`() {
            val rules = catalog.active()
            val epoch = UUID.randomUUID().toString()
            val state = GameSaveState(encounterEpochId = epoch, lastResolvedAt = 1000.0)
            assertFalse(EncounterProgressPolicy.advance(state, rules, 25, 0, epoch, 1179.0))
            assertEquals(25, state.encounterXP)
            assertFalse(EncounterProgressPolicy.advance(state, rules, 0, 0, epoch, 1180.0))
            assertTrue(EncounterProgressPolicy.advance(state, rules, 1, 0, epoch, 1180.0))
            val old = GameSaveState(encounterXP = 75, encounterProgressRemainder = 170, encounterProgressVersion = "hgss-wild-v5")
            assertFalse(EncounterProgressPolicy.advance(old, rules, 0, 0, null, 2000.0))
            assertEquals(25, old.encounterXP)
            assertEquals(0, old.encounterProgressRemainder)
            val fraction = GameSaveState(encounterEpochId = epoch)
            for (index in 1..179) assertFalse(EncounterProgressPolicy.advance(fraction, rules, 0, 1, epoch, 2000.0))
            assertTrue(EncounterProgressPolicy.advance(fraction, rules, 0, 1, epoch, 2000.0))
            val stale = GameSaveState(encounterEpochId = epoch)
            assertFalse(EncounterProgressPolicy.advance(stale, rules, 100, 30, "old", 2000.0))
            assertEquals(0, stale.encounterXP)
            state.pendingEncounter = SaveEncounter(SavePokemon(), 0.0)
            assertFalse(EncounterProgressPolicy.advance(state, rules, 100, 30, epoch, 2000.0))
            assertEquals(0, state.encounterXP)
        }

        companion object {
            @Container @JvmStatic
            val postgres = PostgreSQLContainer("postgres:18-alpine")

            @DynamicPropertySource @JvmStatic
            fun database(registry: DynamicPropertyRegistry) {
                registry.add("spring.datasource.url", postgres::getJdbcUrl)
                registry.add("spring.datasource.username", postgres::getUsername)
                registry.add("spring.datasource.password", postgres::getPassword)
            }
        }
    }
