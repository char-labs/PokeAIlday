package com.pokeailday.identity.infrastructure.persistence

import com.pokeailday.identity.api.response.DeviceSessionResponse
import com.pokeailday.identity.application.DeviceSessionService
import com.pokeailday.identity.application.TokenHash
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.http.HttpStatus
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.transaction.PlatformTransactionManager
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.server.ResponseStatusException
import org.testcontainers.containers.PostgreSQLContainer
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import java.time.Instant
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest
@ActiveProfiles("test")
class DeviceSessionConcurrencyIntegrationTest
    @Autowired
    constructor(
        private val repository: JooqIdentityRepository,
        private val service: DeviceSessionService,
        transactionManager: PlatformTransactionManager,
    ) {
        private val transactions = TransactionTemplate(transactionManager)

        @Test
        fun `concurrent exchange consumes a login code only once`() {
            val code = UUID.randomUUID().toString()
            val userId = UUID.randomUUID()
            val deviceId = UUID.randomUUID()
            transactions.executeWithoutResult {
                repository.insertLoginCode(
                    TokenHash.sha256(code),
                    userId,
                    deviceId,
                    "Concurrent Mac",
                    Instant.now().plusSeconds(600),
                )
            }

            val results = concurrently { service.exchange(code) }

            assertSingleWinner(results)
            val winner = results.single { it.isSuccess }.getOrThrow()
            assertEquals(userId, winner.userId)
            assertNotNull(repository.authenticate(TokenHash.sha256(winner.token)))
            assertNull(repository.consumeLoginCode(TokenHash.sha256(code)))
        }

        @Test
        fun `concurrent refresh rotates the same token only once`() {
            val token = UUID.randomUUID().toString()
            val principal =
                transactions.execute {
                    repository.insertSession(
                        UUID.randomUUID(),
                        UUID.randomUUID(),
                        "Concurrent Mac",
                        TokenHash.sha256(token),
                        Instant.now().plusSeconds(600),
                    )
                    repository.authenticate(TokenHash.sha256(token))!!
                }!!

            val results = concurrently { service.refresh(token, principal) }

            assertSingleWinner(results)
            val winner = results.single { it.isSuccess }.getOrThrow()
            assertEquals(principal.userId, winner.userId)
            assertNull(repository.authenticate(TokenHash.sha256(token)))
            assertNotNull(repository.authenticate(TokenHash.sha256(winner.token)))
        }

        private fun assertSingleWinner(results: List<Result<DeviceSessionResponse>>) {
            assertEquals(1, results.count { it.isSuccess })
            assertEquals(CONTENDERS - 1, results.count { it.isFailure })
            results.filter { it.isFailure }.forEach { result ->
                val error = result.exceptionOrNull()
                assertTrue(error is ResponseStatusException, "Unexpected failure: $error")
                assertEquals(HttpStatus.UNAUTHORIZED, (error as ResponseStatusException).statusCode)
            }
        }

        private fun concurrently(action: () -> DeviceSessionResponse): List<Result<DeviceSessionResponse>> {
            val ready = CountDownLatch(CONTENDERS)
            val start = CountDownLatch(1)
            val executor = Executors.newFixedThreadPool(CONTENDERS)
            try {
                val futures =
                    (1..CONTENDERS).map {
                        executor.submit<Result<DeviceSessionResponse>> {
                            ready.countDown()
                            check(start.await(10, TimeUnit.SECONDS)) { "Concurrent test start timed out" }
                            runCatching(action)
                        }
                    }
                assertTrue(ready.await(10, TimeUnit.SECONDS), "Concurrent workers did not become ready")
                start.countDown()
                return futures.map { it.get(20, TimeUnit.SECONDS) }
            } finally {
                start.countDown()
                executor.shutdownNow()
                check(executor.awaitTermination(10, TimeUnit.SECONDS)) { "Concurrent workers did not terminate" }
            }
        }

        companion object {
            private const val CONTENDERS = 4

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
