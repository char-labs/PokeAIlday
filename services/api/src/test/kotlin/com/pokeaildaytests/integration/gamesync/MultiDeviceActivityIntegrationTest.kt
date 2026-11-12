package com.pokeaildaytests.integration.gamesync

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.gamesync.GameCommandConflict
import com.pokeailday.gamesync.api.request.ActivityBatchRequest
import com.pokeailday.gamesync.api.request.ActivityRangeRequest
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.application.ActivityGrowthService
import com.pokeailday.gamesync.application.ActivityService
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.gamesync.application.GameSaveApplicationService
import com.pokeailday.gamesync.application.GameSaveWriteResult
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveInventory
import com.pokeailday.gamesync.domain.snapshot.SaveMove
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import com.pokeailday.platform.events.FailedModuleEventRecovery
import com.pokeaildaytests.support.seedAccount
import org.awaitility.Awaitility.await
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.extension.ExtendWith
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.beans.factory.annotation.Qualifier
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.test.system.CapturedOutput
import org.springframework.boot.test.system.OutputCaptureExtension
import org.springframework.modulith.events.EventPublication
import org.springframework.modulith.events.core.EventPublicationRegistry
import org.springframework.scheduling.concurrent.ThreadPoolTaskExecutor
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.transaction.PlatformTransactionManager
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.server.ResponseStatusException
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.time.Duration
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(
    classes = [PokeAIldayApplication::class],
    properties = ["pokeailday.events.recovery.minimum-age=0s", "pokeailday.events.recovery.interval=1h"],
)
@ActiveProfiles("test")
class MultiDeviceActivityIntegrationTest
    @Autowired
    constructor(
        private val activities: ActivityService,
        private val saves: GameSaveApplicationService,
        private val commands: GameCommandService,
        private val growth: ActivityGrowthService,
        private val codec: GameSnapshotCodec,
        private val dsl: DSLContext,
        private val transactions: PlatformTransactionManager,
        private val recovery: FailedModuleEventRecovery,
        private val publications: EventPublicationRegistry,
        @Qualifier("applicationTaskExecutor") private val moduleExecutor: ThreadPoolTaskExecutor,
    ) {
        @Test
        fun `activation is idempotent and activated snapshots cannot overwrite server growth`() {
            val owner = dsl.seedAccount()
            val baseline = baseline()
            assertTrue(saves.put(owner, SaveWriteRequest(0, 1, baseline)) is GameSaveWriteResult.Saved)
            val active = activities.activate(owner)
            assertEquals(1, active.state.activitySyncVersion)
            assertEquals(active, activities.activate(owner))
            val overwrite = codec.copy(active.state)
            val overwritePokemon = overwrite.activePokemon()!!
            overwritePokemon.progression.profile.experience += 1000
            assertTrue(saves.put(owner, SaveWriteRequest(active.version, 1, overwrite)) is GameSaveWriteResult.Conflict)
            assertEquals(active, saves.get(owner))
        }

        @Test
        fun `whole snapshots cannot forge activity activation or control metadata`() {
            val forgeries: List<(GameSaveState) -> Unit> =
                listOf(
                    { it.activitySyncVersion = 1 },
                    { it.encounterEpochId = UUID.randomUUID().toString() },
                    { it.activityRemainder = 1 },
                    { it.battleControlDeviceId = UUID.randomUUID().toString() },
                    { it.battleControlGeneration = 1 },
                    { it.encounterNotificationClaimed = true },
                )
            for (forge in forgeries) {
                val owner = dsl.seedAccount()
                val request = baseline()
                forge(request)
                val failure = assertThrows(ResponseStatusException::class.java) { saves.put(owner, SaveWriteRequest(0, 1, request)) }
                assertEquals(400, failure.statusCode.value())
                assertNull(saves.get(owner))
                assertTrue(saves.put(owner, SaveWriteRequest(0, 1, baseline())) is GameSaveWriteResult.Saved)
                val updateFailure =
                    assertThrows(ResponseStatusException::class.java) { saves.put(owner, SaveWriteRequest(1, 1, request)) }
                assertEquals(400, updateFailure.statusCode.value())
            }
            val empty = dsl.seedAccount()
            assertTrue(saves.put(empty, SaveWriteRequest(0, 1, GameSaveState())) is GameSaveWriteResult.Saved)
            assertEquals(422, assertThrows(ResponseStatusException::class.java) { activities.activate(empty) }.statusCode.value())
        }

        @Test
        fun `two devices combine growth and overlapping copied sources pay their union once`() {
            val owner = UUID.randomUUID()
            val initial = activate(owner)
            val epoch = initial.state.encounterEpochId
            val first = activities.submit(owner, batch(epoch, 0, 20))
            assertEquals(20, first.state.encounterXP)
            val request = batch(epoch, 10, 75)
            val second = activities.submit(owner, request)
            assertNotNull(second.state.pendingEncounter)
            assertEquals(0, second.state.encounterXP)
            val secondPokemon = second.state.activePokemon()!!
            assertEquals(507L, secondPokemon.progression.profile.experience)
            assertEquals(500L, second.state.activityRemainder)
            assertEquals(second, activities.submit(owner, request))
            val duplicate = activities.submit(owner, batch(epoch, 0, 75))
            assertEquals(second.state, duplicate.state)
            assertEquals(75L, coverage(owner))
            val otherOwner = UUID.randomUUID()
            val other = activate(otherOwner)
            val independent = activities.submit(otherOwner, batch(other.state.encounterEpochId, 0, 50))
            assertEquals(0, independent.state.encounterXP)
            val independentPokemon = independent.state.activePokemon()!!
            assertEquals(505L, independentPokemon.progression.profile.experience)
        }

        @Test
        fun `pending and stale epoch activity grows without banking and new epoch respects cooldown`() {
            val owner = UUID.randomUUID()
            val initial = activate(owner)
            val epoch = initial.state.encounterEpochId
            activities.submit(owner, batch(epoch, 0, 75))
            val waiting = activities.submit(owner, batch(epoch, 75, 175))
            assertEquals(0, waiting.state.encounterXP)
            val waitingPokemon = waiting.state.activePokemon()!!
            assertEquals(517L, waitingPokemon.progression.profile.experience)
            val resolved = command(owner, waiting, "runAway", UUID.randomUUID())
            assertNotNull(resolved.state.encounterEpochId)
            assertNotEquals(epoch, resolved.state.encounterEpochId)
            val late = activities.submit(owner, batch(epoch, 175, 250))
            assertEquals(0, late.state.encounterXP)
            assertNull(late.state.pendingEncounter)
            val fresh = activities.submit(owner, batch(resolved.state.encounterEpochId, 250, 324))
            assertEquals(25, fresh.state.encounterXP)
            val next = activities.submit(owner, batch(resolved.state.encounterEpochId, 324, 325))
            assertNull(next.state.pendingEncounter)
            assertEquals(25, next.state.encounterXP)
        }

        @Test
        fun `rolled back activity removes ranges save encounter and receipt and retries once`() {
            val owner = UUID.randomUUID()
            val initial = activate(owner)
            val request = batch(initial.state.encounterEpochId, 0, 75)
            assertThrows(IllegalStateException::class.java) {
                TransactionTemplate(transactions).executeWithoutResult {
                    activities.submit(owner, request)
                    error("Forced rollback after all activity writes")
                }
            }
            assertEquals(initial, saves.get(owner))
            assertEquals(0, ledgerCount(owner))
            val result = activities.submit(owner, request)
            assertNotNull(result.state.pendingEncounter)
            assertEquals(result, activities.submit(owner, request))
            assertEquals(1, ledgerCount(owner))
        }

        @Test
        fun `level costs carry remainder and evolution waits for explicit decision`() {
            val state = baseline(level = 15, experience = 1599)
            growth.apply(state, 100)
            val pokemon = state.activePokemon()!!
            assertEquals(16, pokemon.level())
            assertEquals(1600L, pokemon.progression.profile.experience)
            assertEquals(1000L, pokemon.progression.remainingTokens)
            assertEquals("Ivysaur", pokemon.progression.pendingEvolution!!.targetSpeciesName)
            assertEquals("Bulbasaur", pokemon.progression.profile.speciesName)
            growth.acceptEvolution(state)
            assertEquals("Ivysaur", pokemon.progression.profile.speciesName)
            assertNull(pokemon.progression.pendingEvolution)
            val cancelled = baseline(level = 15, experience = 1599)
            growth.apply(cancelled, 100)
            growth.cancelEvolution(cancelled)
            val cancelledPokemon = cancelled.activePokemon()!!
            assertEquals("Bulbasaur", cancelledPokemon.progression.profile.speciesName)
            assertNull(cancelledPokemon.progression.pendingEvolution)
        }

        @Test
        fun `battle takeover fences late turns while replay remains idempotent`() {
            val owner = UUID.randomUUID()
            val initial = activate(owner)
            val appeared = activities.submit(owner, batch(initial.state.encounterEpochId, 0, 75))
            val deviceA = UUID.randomUUID()
            val deviceB = UUID.randomUUID()
            val battle = command(owner, appeared, "startBattle", deviceA)
            assertEquals(deviceA.toString(), battle.state.battleControlDeviceId)
            val foreign = request(battle, "strike", item = "0")
            assertThrows(GameCommandConflict::class.java) { commands.execute(owner, foreign, deviceB) }
            val control = command(owner, battle, "takeControl", deviceB)
            assertTrue(control.state.battleControlGeneration > battle.state.battleControlGeneration)
            val stale = request(control, "strike", item = "0").copy(controlGeneration = battle.state.battleControlGeneration)
            assertThrows(GameCommandConflict::class.java) { commands.execute(owner, stale, deviceA) }
            val escape = request(control, "runAway")
            val escaped = commands.execute(owner, escape, deviceB)
            assertNull(escaped.state.battle)
            assertNull(escaped.state.battleControlDeviceId)
            assertNotNull(escaped.state.encounterEpochId)
            assertEquals(escaped, commands.execute(owner, escape, deviceB))
        }

        @Test
        fun `same battle version and encounter notification claim commit only once`() {
            val owner = UUID.randomUUID()
            val initial = activate(owner)
            val appeared = activities.submit(owner, batch(initial.state.encounterEpochId, 0, 75))
            val notificationClaims =
                parallel(2) { index ->
                    runCatching { command(owner, appeared, "claimEncounterNotification", UUID(0, index.toLong() + 1)) }
                }
            assertEquals(1, notificationClaims.count { it.isSuccess })
            val claimed = saves.get(owner)!!
            assertTrue(claimed.state.encounterNotificationClaimed)
            val device = UUID.randomUUID()
            val battle = command(owner, claimed, "startBattle", device)
            val turns = parallel(2) { runCatching { command(owner, battle, "runAway", device) } }
            assertEquals(1, turns.count { it.isSuccess })
            assertEquals(battle.version + 1, saves.get(owner)!!.version)
        }

        @Test
        fun `invalid ranges and reused activity IDs roll back their entire batch`() {
            val owner = UUID.randomUUID()
            val initial = activate(owner)
            val valid = batch(initial.state.encounterEpochId, 0, 1)
            val invalid = valid.copy(activities = listOf(valid.activities.single().copy(sourceKey = "raw-log-path")))
            assertEquals(400, assertThrows(ResponseStatusException::class.java) { activities.submit(owner, invalid) }.statusCode.value())
            assertEquals(0, ledgerCount(owner))
            val committed = activities.submit(owner, valid)
            val reused = valid.activities.single().copy(endCredit = 2)
            val freshRange = valid.activities.single().copy(eventId = UUID.randomUUID(), startCredit = 1, endCredit = 2)
            val request = valid.copy(batchId = UUID.randomUUID(), activities = listOf(freshRange, reused))
            assertEquals(400, assertThrows(ResponseStatusException::class.java) { activities.submit(owner, request) }.statusCode.value())
            assertEquals(1, ledgerCount(owner))
            assertEquals(committed, saves.get(owner))
        }

        @Test
        @ExtendWith(OutputCaptureExtension::class)
        fun `executor overflow commits core activity and recovers its persisted publication`(output: CapturedOutput) {
            val owner = UUID.randomUUID()
            val initial = activate(owner)
            await().atMost(Duration.ofSeconds(10)).untilAsserted {
                assertEquals(0, publicationCount(owner))
                assertEquals(0, moduleExecutor.activeCount)
                assertTrue(moduleExecutor.threadPoolExecutor.queue.isEmpty())
            }
            val ready = CountDownLatch(4)
            val release = CountDownLatch(1)
            val request = batch(initial.state.encounterEpochId, 0, 10)
            lateinit var committed: GameSaveResponse
            try {
                repeat(4) {
                    moduleExecutor.execute {
                        ready.countDown()
                        check(release.await(60, TimeUnit.SECONDS)) { "Overflow fixture did not release workers" }
                    }
                }
                check(ready.await(10, TimeUnit.SECONDS))
                repeat(256) { moduleExecutor.execute {} }
                assertEquals(0, moduleExecutor.threadPoolExecutor.queue.remainingCapacity())
                committed = activities.submit(owner, request)
                val pokemon = committed.state.pokemon.single()
                assertEquals(501L, pokemon.progression.profile.experience)
                assertEquals(10, committed.state.encounterXP)
                assertEquals(committed, saves.get(owner))
                assertEquals(1, ledgerCount(owner))
                val ownerField = field(name("owner_id"), SQLDataType.UUID)
                val commandField = field(name("command_id"), SQLDataType.UUID)
                assertEquals(
                    1,
                    dsl.fetchCount(table(name("game_command_receipts")), ownerField.eq(owner).and(commandField.eq(request.batchId))),
                )
                assertEquals(1, publicationCount(owner))
                assertEquals(initial.version, projectedVersion(owner))
                assertTrue(output.all.contains("TaskRejectedException"))
            } finally {
                release.countDown()
            }
            await().atMost(Duration.ofSeconds(10)).untilAsserted {
                assertEquals(0, moduleExecutor.activeCount)
                assertTrue(moduleExecutor.threadPoolExecutor.queue.isEmpty())
            }
            await().pollInterval(Duration.ofMillis(200)).atMost(Duration.ofSeconds(15)).untilAsserted {
                markStaleForTest()
                recovery.resubmitFailedPublications()
                assertEquals(committed.version, projectedVersion(owner))
                assertEquals(0, publicationCount(owner))
            }
            assertEquals(committed, activities.submit(owner, request))
            println("ACTIVITY_OVERFLOW coreCommitted=true persistedWhileRejected=1 recovered=true duplicatePaid=false")
        }

        @Test
        @ExtendWith(OutputCaptureExtension::class)
        fun `load matrix preserves exact credit totals for 2 16 and 32 workers`(output: CapturedOutput) {
            val operationsPerWorker = 20
            for (workers in listOf(2, 16, 32)) {
                for (mode in listOf("same-account", "different-accounts", "duplicate-range")) {
                    val warmOwner = UUID.randomUUID()
                    val warmState = activate(warmOwner)
                    repeat(10) { index ->
                        activities.submit(warmOwner, batch(warmState.state.encounterEpochId, index.toLong(), index.toLong() + 1))
                    }
                    val owners = List(if (mode == "different-accounts") workers else 1) { UUID.randomUUID() }
                    val initial = owners.map(::activate)
                    val captureStart = output.all.length
                    val started = System.nanoTime()
                    val workerResults =
                        parallel(workers) { index ->
                            val accountIndex = if (mode == "different-accounts") index else 0
                            List(operationsPerWorker) { operation ->
                                val start =
                                    when (mode) {
                                        "duplicate-range" -> 0L
                                        "different-accounts" -> operation.toLong()
                                        else -> (index * operationsPerWorker + operation).toLong()
                                    }
                                val request = batch(initial[accountIndex].state.encounterEpochId, start, start + 1)
                                val before = System.nanoTime()
                                val result = runCatching { activities.submit(owners[accountIndex], request) }
                                Pair(result, (System.nanoTime() - before) / 1000000.0)
                            }
                        }
                    val results = workerResults.flatten()
                    val elapsed = (System.nanoTime() - started) / 1000000000.0
                    val latencies = results.map { it.second }.sorted()
                    assertTrue(results.all { it.first.isSuccess }, results.mapNotNull { it.first.exceptionOrNull() }.joinToString())
                    val operationCount = workers * operationsPerWorker
                    val expected = if (mode == "duplicate-range") 1L else operationCount.toLong()
                    assertEquals(expected, owners.sumOf(::coverage))
                    for (index in owners.indices) {
                        val credits =
                            when (mode) {
                                "duplicate-range" -> 1
                                "different-accounts" -> operationsPerWorker
                                else -> operationCount
                            }
                        val final = saves.get(owners[index])!!.state
                        val expectedXP = if (credits >= 25) 0 else credits
                        assertEquals(expectedXP, final.encounterXP)
                        assertEquals(credits >= 25, final.pendingEncounter != null)
                        val writerCount = if (mode == "different-accounts") 1 else workers
                        val expectedVersion = initial[index].version + operationsPerWorker * writerCount
                        assertEquals(expectedVersion, saves.get(owners[index])!!.version)
                        val pokemon = final.activePokemon()!!
                        assertEquals(500L + credits / 10, pokemon.progression.profile.experience)
                        assertEquals((credits % 10) * 100L, pokemon.progression.remainingTokens)
                    }
                    val measuredRejectionLogs =
                        Regex("TaskRejectedException:").findAll(output.all.substring(captureStart)).count()
                    val incompleteBeforeRecovery = owners.sumOf(::publicationCount)
                    var recoveryPasses = 0
                    await().pollInterval(Duration.ofMillis(200)).atMost(Duration.ofSeconds(60)).untilAsserted {
                        // Exercise the real staleness monitor API with shorter test-only
                        // thresholds; production keeps its documented five-minute window.
                        markStaleForTest()
                        recovery.resubmitFailedPublications()
                        recoveryPasses += 1
                        for (owner in owners) {
                            val projectionVersion = field(name("save_version"), SQLDataType.BIGINT)
                            val projected =
                                dsl
                                    .select(projectionVersion)
                                    .from(table(name("realtime_save_versions")))
                                    .where(field(name("owner_id"), SQLDataType.UUID).eq(owner))
                                    .fetchOne(projectionVersion)
                            assertEquals(saves.get(owner)!!.version, projected)
                            assertEquals(0, publicationCount(owner))
                        }
                    }
                    println(
                        "ACTIVITY_LOAD workers=$workers operations=$operationCount mode=$mode throughput=${operationCount / elapsed}rps " +
                            "p50ms=${latencies[(latencies.size - 1) / 2]} p95ms=${latencies[(latencies.size * 95 + 99) / 100 - 1]} " +
                            "maxms=${latencies.last()} coreErrors=0 credits=$expected " +
                            "dispatchRejectionLogEntries=$measuredRejectionLogs incompleteBeforeRecovery=$incompleteBeforeRecovery " +
                            "recoveryPasses=$recoveryPasses projectionSettled=true",
                    )
                }
            }
        }

        private fun activate(owner: UUID): GameSaveResponse {
            dsl.seedAccount(owner)
            check(saves.put(owner, SaveWriteRequest(0, 1, baseline())) is GameSaveWriteResult.Saved)
            return activities.activate(owner)
        }

        private fun baseline(
            level: Int = 5,
            experience: Long = 500,
        ): GameSaveState {
            val pokemon =
                SavePokemon(
                    id = UUID.randomUUID().toString(),
                    hp = 20 + level * 2,
                    progression = SaveProgression(profile = SaveProfile("Bulbasaur", level, experience)),
                    moves = mutableListOf(SaveMove("Tackle", 35, 35, 35)),
                )
            return GameSaveState(
                activeID = pokemon.id,
                pokemon = mutableListOf(pokemon),
                money = 3000,
                inventory = SaveInventory(mutableMapOf("pokeBall" to 5)),
            )
        }

        private fun batch(
            epoch: String?,
            start: Long,
            end: Long,
        ): ActivityBatchRequest =
            ActivityBatchRequest(UUID.randomUUID(), epoch, listOf(ActivityRangeRequest(UUID.randomUUID(), "a".repeat(64), start, end)))

        private fun request(
            current: GameSaveResponse,
            action: String,
            item: String? = null,
        ): GameCommandRequest =
            GameCommandRequest(
                UUID.randomUUID(),
                current.version,
                action,
                item = item,
                controlGeneration = current.state.battleControlGeneration,
            )

        private fun command(
            owner: UUID,
            current: GameSaveResponse,
            action: String,
            device: UUID,
        ): GameSaveResponse = commands.execute(owner, request(current, action), device)

        private fun ledgerCount(owner: UUID): Int =
            dsl.fetchCount(table(name("game_activity_ranges")), field(name("owner_id"), SQLDataType.UUID).eq(owner))

        private fun publicationCount(owner: UUID): Int =
            dsl.fetchCount(
                table(name("event_publication")),
                field(name("serialized_event"), SQLDataType.CLOB).contains(owner.toString()),
            )

        private fun projectedVersion(owner: UUID): Long? {
            val version = field(name("save_version"), SQLDataType.BIGINT)
            return dsl
                .select(version)
                .from(table(name("realtime_save_versions")))
                .where(field(name("owner_id"), SQLDataType.UUID).eq(owner))
                .fetchOne(version)
        }

        private fun markStaleForTest() {
            publications.markStalePublicationsFailed { status ->
                when (status) {
                    EventPublication.Status.PUBLISHED, EventPublication.Status.RESUBMITTED -> Duration.ofSeconds(1)
                    else -> Duration.ofSeconds(10)
                }
            }
        }

        private fun coverage(owner: UUID): Long {
            val rows =
                dsl
                    .select(field(name("start_credit"), SQLDataType.BIGINT), field(name("end_credit"), SQLDataType.BIGINT))
                    .from(table(name("game_activity_ranges")))
                    .where(field(name("owner_id"), SQLDataType.UUID).eq(owner))
                    .orderBy(field(name("start_credit"), SQLDataType.BIGINT))
                    .fetch()
            var end = 0L
            var total = 0L
            for (row in rows) {
                total += maxOf(0, row.value2()!! - maxOf(end, row.value1()!!))
                end = maxOf(end, row.value2()!!)
            }
            return total
        }

        private fun <T> parallel(
            workers: Int,
            action: (Int) -> T,
        ): List<T> {
            val executor = Executors.newFixedThreadPool(workers)
            val ready = CountDownLatch(workers)
            val start = CountDownLatch(1)
            try {
                val jobs =
                    List(workers) { index ->
                        executor.submit<T> {
                            ready.countDown()
                            check(start.await(30, TimeUnit.SECONDS))
                            action(index)
                        }
                    }
                check(ready.await(30, TimeUnit.SECONDS))
                start.countDown()
                return jobs.map { it.get(120, TimeUnit.SECONDS) }
            } finally {
                start.countDown()
                executor.shutdownNow()
                check(executor.awaitTermination(30, TimeUnit.SECONDS))
            }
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
