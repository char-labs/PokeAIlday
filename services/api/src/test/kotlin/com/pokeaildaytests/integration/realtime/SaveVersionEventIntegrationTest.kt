package com.pokeaildaytests.integration.realtime

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.gamesync.GameCommandConflict
import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.gamesync.application.GameSaveApplicationService
import com.pokeailday.gamesync.application.GameSaveWriteResult
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.application.AccountDeletionService
import com.pokeailday.platform.events.FailedModuleEventRecovery
import com.pokeailday.realtime.infrastructure.persistence.JooqSaveVersionProjection
import com.pokeaildaytests.support.saveRequest
import com.pokeaildaytests.support.seedAccount
import org.awaitility.Awaitility.await
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.mockito.Mockito.doThrow
import org.mockito.Mockito.mockingDetails
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.ApplicationEventPublisher
import org.springframework.http.HttpStatus
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean
import org.springframework.transaction.PlatformTransactionManager
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.server.ResponseStatusException
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import tools.jackson.databind.ObjectMapper
import java.time.Duration
import java.time.Instant
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(
    classes = [PokeAIldayApplication::class],
    properties = [
        "pokeailday.events.recovery.minimum-age=0s",
        "pokeailday.events.recovery.interval=1h",
    ],
)
@ActiveProfiles("test")
class SaveVersionEventIntegrationTest
    @Autowired
    constructor(
        private val deletion: AccountDeletionService,
        private val saves: GameSaveApplicationService,
        private val commands: GameCommandService,
        private val publisher: ApplicationEventPublisher,
        private val recovery: FailedModuleEventRecovery,
        private val dsl: DSLContext,
        private val mapper: ObjectMapper,
        transactionManager: PlatformTransactionManager,
    ) {
        @MockitoSpyBean
        private lateinit var projection: JooqSaveVersionProjection

        private val transactions = TransactionTemplate(transactionManager)
        private val projections = table(name("realtime_save_versions"))
        private val projectionOwner = field(name("owner_id"), SQLDataType.UUID)
        private val projectionVersion = field(name("save_version"), SQLDataType.BIGINT)
        private val projectionEventId = field(name("event_id"), SQLDataType.UUID)
        private val publications = table(name("event_publication"))
        private val serializedEvent = field(name("serialized_event"), SQLDataType.CLOB)
        private val publicationStatus = field(name("status"), SQLDataType.VARCHAR)

        @Test
        fun `save commit asynchronously advances projection and completes publication`() {
            val owner = dsl.seedAccount()
            val result = saves.put(owner, initialSave())
            assertTrue(result is GameSaveWriteResult.Saved)

            awaitSettled(owner, 1)
            assertEquals(1, deliveryCount(owner))
        }

        @Test
        fun `source rollback leaves no projection or persisted publication`() {
            val owner = dsl.seedAccount()
            transactions.executeWithoutResult { status ->
                saves.put(owner, initialSave())
                status.setRollbackOnly()
            }

            assertNull(saves.get(owner))
            await().during(Duration.ofMillis(300)).atMost(Duration.ofSeconds(3)).untilAsserted {
                assertNull(projectedVersion(owner))
                assertEquals(0, publicationCount(owner))
                assertEquals(0, deliveryCount(owner))
            }
        }

        @Test
        fun `save conflict and command replay do not publish duplicate changes`() {
            val owner = dsl.seedAccount()
            saves.put(owner, initialSave())
            awaitSettled(owner, 1)
            assertTrue(saves.put(owner, initialSave()) is GameSaveWriteResult.Conflict)
            val command = GameCommandRequest(UUID.randomUUID(), 1, "rest")
            val first = commands.execute(owner, command)
            awaitSettled(owner, 2)
            val replay = commands.execute(owner, command)
            assertEquals(first.version, replay.version)
            assertThrows(GameCommandConflict::class.java) {
                commands.execute(owner, command.copy(commandId = UUID.randomUUID()))
            }
            await().during(Duration.ofMillis(300)).atMost(Duration.ofSeconds(3)).untilAsserted {
                assertEquals(2, deliveryCount(owner))
                assertEquals(0, publicationCount(owner))
            }
        }

        @Test
        fun `concurrent out of order and duplicate deliveries retain highest version`() {
            val owner = dsl.seedAccount()
            val duplicate = GameSaveChanged(UUID.randomUUID(), owner, 3, Instant.now())
            val highest = GameSaveChanged(UUID.randomUUID(), owner, 8, Instant.now())
            val events =
                listOf(
                    duplicate,
                    highest,
                    GameSaveChanged(UUID.randomUUID(), owner, 1, Instant.now()),
                    duplicate.copy(eventId = UUID.randomUUID()),
                )
            val ready = CountDownLatch(events.size)
            val start = CountDownLatch(1)
            val executor = Executors.newFixedThreadPool(events.size)
            try {
                val futures =
                    events.map { event ->
                        executor.submit {
                            ready.countDown()
                            check(start.await(10, TimeUnit.SECONDS))
                            transactions.executeWithoutResult { publisher.publishEvent(event) }
                        }
                    }
                assertTrue(ready.await(10, TimeUnit.SECONDS))
                start.countDown()
                futures.forEach { it.get(20, TimeUnit.SECONDS) }
            } finally {
                start.countDown()
                executor.shutdownNow()
                check(executor.awaitTermination(10, TimeUnit.SECONDS))
            }
            awaitSettled(owner, 8)
            // Separate source publications have distinct identities. Duplicate effects
            // are redeliveries, not publishing the same object into the registry twice.
            transactions.executeWithoutResult {
                projection.advance(highest)
                projection.advance(highest)
                projection.advance(duplicate)
            }
            assertEquals(8L, projectedVersion(owner))
            assertEquals(
                highest.eventId,
                dsl
                    .select(projectionEventId)
                    .from(projections)
                    .where(projectionOwner.eq(owner))
                    .fetchOne(projectionEventId),
            )
            assertEquals(0, publicationCount(owner))
        }

        @Test
        fun `failed listener publication persists and is successfully resubmitted`() {
            val owner = dsl.seedAccount()
            val event = GameSaveChanged(UUID.randomUUID(), owner, 4, Instant.now())
            doThrow(IllegalStateException("Injected projection failure"))
                .doCallRealMethod()
                .`when`(projection)
                .advance(event)

            transactions.executeWithoutResult { publisher.publishEvent(event) }

            await().atMost(Duration.ofSeconds(10)).untilAsserted {
                assertEquals(1, publicationCount(owner, "FAILED"))
                assertNull(projectedVersion(owner))
            }
            recovery.resubmitFailedPublications()
            awaitSettled(owner, 4)
            assertEquals(2, deliveryCount(owner))
        }

        @Test
        fun `initial save from previously authenticated device cannot recreate deleted account data`() {
            val owner = dsl.seedAccount()
            val authenticated = AuthenticatedDevice(owner, UUID.randomUUID(), UUID.randomUUID())
            deletion.delete(authenticated)

            val failure =
                assertThrows(ResponseStatusException::class.java) {
                    saves.put(authenticated.userId, initialSave())
                }
            assertEquals(HttpStatus.UNAUTHORIZED, failure.statusCode)
            assertNull(saves.get(owner))
            assertEquals(0, publicationCount(owner))
        }

        @Test
        fun `delayed save event completes without restoring deleted projection`() {
            val owner = dsl.seedAccount()
            saves.put(owner, initialSave())
            awaitSettled(owner, 1)
            val delayed = GameSaveChanged(UUID.randomUUID(), owner, 1, Instant.now())

            deletion.delete(AuthenticatedDevice(owner, UUID.randomUUID(), UUID.randomUUID()))
            assertNull(projectedVersion(owner))

            // Model a delivery that already holds the event after deletion purges stored publications.
            transactions.executeWithoutResult { publisher.publishEvent(delayed) }
            await().atMost(Duration.ofSeconds(10)).untilAsserted {
                assertEquals(0, publicationCount(owner))
            }
            assertNull(projectedVersion(owner))
        }

        private fun initialSave(): SaveWriteRequest {
            val pokemonId = UUID.randomUUID()
            val state =
                mapper.readTree(
                    """
                    {"activeID":"$pokemonId","pokemon":[{"id":"$pokemonId","hp":30,
                    "progression":{"profile":{"speciesName":"Bulbasaur","level":10}},
                    "moves":[{"name":"Tackle","power":40,"pp":35,"maxPP":35}]}],
                    "money":3000,"inventory":{"stacks":["pokeBall",5]},"encounterXP":100,"earnedGymBadges":[]}
                    """.trimIndent(),
                )
            return saveRequest(0, 1, state)
        }

        private fun awaitSettled(
            owner: UUID,
            version: Long,
        ) {
            await().atMost(Duration.ofSeconds(10)).untilAsserted {
                assertEquals(version, projectedVersion(owner))
                assertEquals(0, publicationCount(owner))
            }
        }

        private fun projectedVersion(owner: UUID): Long? =
            dsl
                .select(projectionVersion)
                .from(projections)
                .where(projectionOwner.eq(owner))
                .fetchOne(projectionVersion)

        private fun publicationCount(
            owner: UUID,
            status: String? = null,
        ): Int {
            val ownerCondition = serializedEvent.contains(owner.toString())
            return dsl.fetchCount(
                publications,
                if (status == null) ownerCondition else ownerCondition.and(publicationStatus.eq(status)),
            )
        }

        private fun deliveryCount(owner: UUID): Int =
            mockingDetails(projection).invocations.count { invocation ->
                invocation.method.name == "advance" && (invocation.arguments.firstOrNull() as? GameSaveChanged)?.ownerId == owner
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
