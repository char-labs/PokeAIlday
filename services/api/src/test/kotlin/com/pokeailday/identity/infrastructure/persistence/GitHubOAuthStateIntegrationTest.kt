package com.pokeailday.identity.infrastructure.persistence

import com.pokeailday.identity.DeviceSessionFilter
import com.pokeailday.identity.api.controller.GitHubOAuthController
import com.pokeailday.identity.application.GitHubOAuthService
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get
import org.springframework.test.web.servlet.setup.MockMvcBuilders
import org.springframework.test.web.servlet.setup.StandaloneMockMvcBuilder
import org.springframework.web.util.UriComponentsBuilder
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.time.Instant
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(
    properties = [
        "pokeailday.github.client-id=dummy-id",
        "pokeailday.github.client-secret=dummy-secret",
        "pokeailday.github.callback-url=https://oauth-test.invalid/v1/auth/github/callback",
    ],
)
@ActiveProfiles("test")
class GitHubOAuthStateIntegrationTest
    @Autowired
    constructor(
        controller: GitHubOAuthController,
        authentication: DeviceSessionFilter,
        private val service: GitHubOAuthService,
        private val dsl: DSLContext,
    ) {
        private val mvc = MockMvcBuilders.standaloneSetup(controller).addFilters<StandaloneMockMvcBuilder>(authentication).build()
        private val states = table(name("oauth_states"))
        private val deviceId = field(name("device_id"), SQLDataType.UUID)
        private val expiresAt = field(name("expires_at"), SQLDataType.INSTANT)
        private val stateHash = field(name("state_hash"), SQLDataType.VARCHAR)

        @AfterEach
        fun clearStates() {
            dsl.deleteFrom(states).execute()
        }

        @Test
        fun `anonymous starts reclaim expired states and expired callbacks never leave the app`() {
            val devices = List(9) { UUID.randomUUID() }
            val authorization = devices.map(::start)
            assertEquals(9, dsl.fetchCount(states, deviceId.`in`(devices)))
            dsl
                .update(states)
                .set(expiresAt, Instant.EPOCH)
                .where(deviceId.`in`(devices))
                .execute()

            val expiredState =
                UriComponentsBuilder
                    .fromUriString(authorization.first())
                    .build()
                    .queryParams
                    .getFirst("state")
            val callback =
                mvc
                    .perform(
                        get("/v1/auth/github/callback")
                            .param("code", "dummy-code")
                            .param("state", checkNotNull(expiredState)),
                    ).andReturn()
                    .response
            assertEquals(302, callback.status)
            assertEquals("pokeailday://auth/callback?error=invalid_state", callback.getHeader("Location"))

            val newDevice = UUID.randomUUID()
            start(newDevice)
            assertEquals(0, dsl.fetchCount(states, deviceId.`in`(devices)))
            assertEquals(1, dsl.fetchCount(states, deviceId.eq(newDevice)))

            dsl
                .update(states)
                .set(expiresAt, Instant.EPOCH)
                .where(deviceId.eq(newDevice))
                .execute()
            service.deleteExpiredStates()
            assertEquals(0, dsl.fetchCount(states, deviceId.eq(newDevice)))
        }

        @Test
        fun `concurrent anonymous starts cannot exceed the shared state limit`() {
            val seedDevice = UUID.randomUUID()
            val insert =
                dsl.insertInto(
                    states,
                    stateHash,
                    deviceId,
                    field(name("device_name"), SQLDataType.VARCHAR),
                    field(name("callback_uri"), SQLDataType.VARCHAR),
                    expiresAt,
                )
            val future = Instant.now().plusSeconds(600)
            repeat(9_999) { index ->
                insert.values("seed-$index", seedDevice, "Seed", "pokeailday://auth/callback", future)
            }
            insert.execute()

            val ready = CountDownLatch(2)
            Executors.newFixedThreadPool(2).use { executor ->
                val starts =
                    List(2) {
                        executor.submit<Int> {
                            ready.countDown()
                            check(ready.await(10, TimeUnit.SECONDS))
                            requestStart(UUID.randomUUID()).status
                        }
                    }
                assertEquals(listOf(302, 429), starts.map { it.get(10, TimeUnit.SECONDS) }.sorted())
            }
            assertEquals(10_000, dsl.fetchCount(states))

            dsl
                .update(states)
                .set(expiresAt, Instant.EPOCH)
                .where(stateHash.eq("seed-0"))
                .execute()
            start(UUID.randomUUID())
            assertEquals(10_000, dsl.fetchCount(states))
        }

        private fun start(device: UUID): String {
            val response = requestStart(device)
            assertEquals(302, response.status)
            return checkNotNull(response.getHeader("Location"))
        }

        private fun requestStart(device: UUID) =
            mvc
                .perform(
                    get("/v1/auth/github/start")
                        .param("deviceId", device.toString())
                        .param("deviceName", "Dummy Mac"),
                ).andReturn()
                .response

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
