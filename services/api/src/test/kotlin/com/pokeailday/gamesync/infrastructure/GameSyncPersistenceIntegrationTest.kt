package com.pokeailday.gamesync.infrastructure

import com.pokeaildaytests.support.snapshot
import org.jooq.DSLContext
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.transaction.PlatformTransactionManager
import org.springframework.transaction.support.TransactionTemplate
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import tools.jackson.databind.ObjectMapper
import java.time.Instant
import java.util.UUID

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest
@ActiveProfiles("test")
class GameSyncPersistenceIntegrationTest
    @Autowired
    constructor(
        private val saves: GameSaveRepository,
        private val receipts: GameCommandReceiptStore,
        private val mapper: ObjectMapper,
        private val dsl: DSLContext,
        transactionManager: PlatformTransactionManager,
    ) {
        private val transactions = TransactionTemplate(transactionManager)

        @Test
        fun `save DSL reads JPA writes with row locks and excludes soft deleted rows`() {
            val owner = UUID.randomUUID()
            val state = mapper.readTree("""{"money":3000,"name":"테스트"}""")
            val saved =
                transactions.execute {
                    saves.lock(owner)
                    assertNull(saves.find(owner, lock = true))
                    saves.save(owner, 1, 2, snapshot(state))
                }!!
            val read = transactions.execute { saves.find(owner, lock = true) }!!
            assertEquals(saved.version, read.version)
            assertEquals(saved.schemaVersion, read.schemaVersion)
            assertEquals(snapshot(state), read.state)
            assertEquals(saved.updatedAt, read.updatedAt)
            val updated = transactions.execute { saves.save(owner, 2, 2, snapshot(state)) }!!
            assertEquals(updated.updatedAt, saves.find(owner)!!.updatedAt)
            assertEquals(2L, saves.find(owner)!!.version)
            transactions.executeWithoutResult {
                dsl
                    .update(GameSyncTables.saves)
                    .set(GameSyncTables.deletedAt, Instant.now())
                    .where(GameSyncTables.userId.eq(owner))
                    .execute()
            }
            assertNull(saves.find(owner))
        }

        @Test
        fun `receipt DSL scopes JSON responses to owner and command`() {
            val owner = UUID.randomUUID()
            val command = UUID.randomUUID()
            val response = """{"version":1,"name":"테스트"}"""
            transactions.executeWithoutResult {
                receipts.save(GameCommandReceipt(ownerId = owner, commandId = command, request = "request", response = response))
            }
            val read = receipts.find(owner, command)!!
            assertEquals("request", read.first)
            assertEquals(mapper.readTree(response), mapper.readTree(read.second))
            assertNull(receipts.find(UUID.randomUUID(), command))
            assertNull(receipts.find(owner, UUID.randomUUID()))
        }

        @Test
        fun `save and receipt roll back together without explicit flush`() {
            val owner = UUID.randomUUID()
            val command = UUID.randomUUID()
            transactions.executeWithoutResult { transaction ->
                saves.save(owner, 1, 1, snapshot(mapper.createObjectNode()))
                receipts.save(GameCommandReceipt(ownerId = owner, commandId = command, request = "request", response = "{}"))
                transaction.setRollbackOnly()
            }
            assertNull(saves.find(owner))
            assertNull(receipts.find(owner, command))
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
