package com.pokeailday.gamesync

import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.gamesync.application.GameSaveApplicationService
import com.pokeailday.gamesync.application.GameSaveWriteResult
import com.pokeaildaytests.support.saveRequest
import com.pokeaildaytests.support.seedAccount
import com.pokeaildaytests.support.toWireJson
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.core.task.AsyncTaskExecutor
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import tools.jackson.databind.ObjectMapper
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest
@ActiveProfiles("test")
class GameSaveConcurrencyIntegrationTest
    @Autowired
    constructor(
        private val saves: GameSaveApplicationService,
        private val commands: GameCommandService,
        private val mapper: ObjectMapper,
        private val dsl: DSLContext,
        private val applicationTaskExecutor: AsyncTaskExecutor,
    ) {
        @Test
        fun `application executor runs tasks on virtual threads`() {
            assertTrue(applicationTaskExecutor.submit<Boolean> { Thread.currentThread().isVirtual }.get(10, TimeUnit.SECONDS))
        }

        @Test
        fun `concurrent first writes produce one saved result and one conflict`() {
            val owner = dsl.seedAccount()
            val request = saveRequest(0, 1, mapper.readTree("{\"pokemon\":[],\"money\":3000}"))
            assertWriteRace(owner, request, 1)
        }

        @Test
        fun `concurrent updates with the same version cannot overwrite each other`() {
            val owner = dsl.seedAccount()
            val state = mapper.readTree("{\"pokemon\":[],\"money\":3000}")
            assertTrue(saves.put(owner, saveRequest(0, 1, state)) is GameSaveWriteResult.Saved)
            assertWriteRace(owner, saveRequest(1, 1, state), 2)
        }

        @Test
        fun `concurrent duplicate commands apply purchase once and return the same receipt`() {
            val owner = dsl.seedAccount()
            val pokemon = UUID.randomUUID().toString()
            val state =
                mapper.readTree(
                    """
                    {
                      "activeID":"$pokemon",
                      "pokemon":[{
                        "id":"$pokemon","hp":30,
                        "progression":{"profile":{"speciesName":"Bulbasaur","level":10}},
                        "moves":[{"name":"Tackle","power":40,"pp":35,"maxPP":35}]
                      }],
                      "money":3000,"inventory":{"stacks":["pokeBall",5]},
                      "encounterXP":100,"earnedGymBadges":[]
                    }
                    """.trimIndent(),
                )
            assertTrue(saves.put(owner, saveRequest(0, 1, state)) is GameSaveWriteResult.Saved)
            val request = GameCommandRequest(UUID.randomUUID(), 1, "purchase", "pokeBall")
            val responses = race { commands.execute(owner, request) }
            assertEquals(responses[0], responses[1])
            val stored = saves.get(owner)
            assertNotNull(stored)
            assertEquals(2L, stored!!.version)
            assertEquals(
                2800,
                stored.state
                    .toWireJson()
                    .path("money")
                    .asInt(),
            )
            val receipts = table(name("game_command_receipts"))
            val ownerId = field(name("owner_id"), SQLDataType.UUID)
            val commandId = field(name("command_id"), SQLDataType.UUID)
            assertEquals(1, dsl.fetchCount(receipts, ownerId.eq(owner).and(commandId.eq(request.commandId))))
        }

        private fun assertWriteRace(
            owner: UUID,
            request: SaveWriteRequest,
            expectedVersion: Long,
        ) {
            val results = race { saves.put(owner, request) }
            val saved = results.filterIsInstance<GameSaveWriteResult.Saved>().single()
            val conflict = results.filterIsInstance<GameSaveWriteResult.Conflict>().single()
            assertEquals(expectedVersion, saved.save.version)
            assertEquals(expectedVersion, conflict.current.version)
            assertEquals(saved.save, conflict.current)
            assertEquals(saved.save, saves.get(owner))
        }

        // Calls go through Spring proxies on separate threads: each worker owns its
        // transaction and connection. No outer test transaction hides uncommitted setup.
        private fun <T> race(action: () -> T): List<T> {
            val ready = CountDownLatch(2)
            val start = CountDownLatch(1)
            val executor = Executors.newVirtualThreadPerTaskExecutor()
            try {
                val futures =
                    List(2) {
                        executor.submit<T> {
                            check(Thread.currentThread().isVirtual)
                            ready.countDown()
                            check(start.await(10, TimeUnit.SECONDS)) { "Concurrent start timed out" }
                            action()
                        }
                    }
                check(ready.await(10, TimeUnit.SECONDS)) { "Workers did not become ready" }
                start.countDown()
                return futures.map { it.get(30, TimeUnit.SECONDS) }
            } finally {
                start.countDown()
                executor.shutdownNow()
                check(executor.awaitTermination(10, TimeUnit.SECONDS)) { "Workers did not terminate" }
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
