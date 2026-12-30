package com.pokeailday.identity.infrastructure.persistence

import com.nimbusds.jose.JWSAlgorithm
import com.nimbusds.jose.JWSHeader
import com.nimbusds.jose.crypto.RSASSASigner
import com.nimbusds.jose.jwk.gen.RSAKeyGenerator
import com.nimbusds.jwt.JWTClaimsSet
import com.nimbusds.jwt.SignedJWT
import com.pokeailday.identity.DeviceSessionFilter
import com.pokeailday.identity.GitHubOAuthProperties
import com.pokeailday.identity.GoogleOAuthProperties
import com.pokeailday.identity.api.controller.OAuthController
import com.pokeailday.identity.application.DeviceSessionService
import com.pokeailday.identity.application.GitHubOAuthStrategy
import com.pokeailday.identity.application.GoogleOAuthStrategy
import com.pokeailday.identity.application.OAuthService
import com.pokeailday.identity.application.port.IdentityRepository
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotEquals
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.http.MediaType
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.web.client.MockRestServiceServer
import org.springframework.test.web.client.match.MockRestRequestMatchers.header
import org.springframework.test.web.client.match.MockRestRequestMatchers.requestTo
import org.springframework.test.web.client.response.MockRestResponseCreators.withSuccess
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get
import org.springframework.test.web.servlet.setup.MockMvcBuilders
import org.springframework.test.web.servlet.setup.StandaloneMockMvcBuilder
import org.springframework.transaction.PlatformTransactionManager
import org.springframework.web.client.RestClient
import org.springframework.web.server.ResponseStatusException
import org.springframework.web.util.UriComponentsBuilder
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import tools.jackson.databind.ObjectMapper
import java.time.Instant
import java.util.Date
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(
    properties = [
        "pokeailday.google.client-id=",
        "pokeailday.github.client-id=dummy-id",
        "pokeailday.github.client-secret=dummy-secret",
        "pokeailday.github.callback-url=https://oauth-test.invalid/v1/auth/github/callback",
    ],
)
@ActiveProfiles("test")
class OAuthStateIntegrationTest
    @Autowired
    constructor(
        controller: OAuthController,
        private val authentication: DeviceSessionFilter,
        private val mapper: ObjectMapper,
        private val repository: IdentityRepository,
        private val sessions: DeviceSessionService,
        private val manager: PlatformTransactionManager,
        private val github: GitHubOAuthProperties,
        private val service: OAuthService,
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

        @Test
        fun `unconfigured Google does not disable GitHub or allocate a state`() {
            val response =
                mvc
                    .perform(
                        get("/v1/auth/google/start")
                            .param("deviceId", UUID.randomUUID().toString())
                            .param("deviceName", "Mac"),
                    ).andReturn()
                    .response
            assertEquals(503, response.status)
            assertEquals(0, dsl.fetchCount(states))
            start(UUID.randomUUID())
        }

        @Test
        fun `Google and GitHub isolate accounts and consume only their own states`() {
            val builder = RestClient.builder()
            val upstream = MockRestServiceServer.bindTo(builder).build()
            val client = builder.build()
            val key = RSAKeyGenerator(2048).generate()
            val google = GoogleOAuthProperties("test-google", "dummy-secret", "https://oauth-test.invalid/v1/auth/google/callback")
            val decoder = NimbusJwtDecoder.withPublicKey(key.toRSAPublicKey()).build()
            val strategies = listOf(GitHubOAuthStrategy(github, client, mapper), GoogleOAuthStrategy(google, client, mapper, decoder))
            val oauth = OAuthService(repository, strategies, manager)
            val http = MockMvcBuilders.standaloneSetup(OAuthController(oauth)).addFilters<StandaloneMockMvcBuilder>(authentication).build()
            val device = UUID.randomUUID()

            fun begin(provider: String): Map<String, String> {
                val redirect =
                    http
                        .perform(
                            get("/v1/auth/$provider/start")
                                .param("deviceId", device.toString())
                                .param("deviceName", "Mac"),
                        ).andReturn()
                        .response
                assertEquals(302, redirect.status)
                return UriComponentsBuilder
                    .fromUriString(checkNotNull(redirect.redirectedUrl))
                    .build()
                    .queryParams
                    .toSingleValueMap()
            }

            fun finish(
                provider: String,
                state: String,
            ): String {
                val response =
                    http
                        .perform(
                            get("/v1/auth/$provider/callback")
                                .param("code", "dummy-code")
                                .param("state", state),
                        ).andReturn()
                        .response
                assertEquals(302, response.status)
                return checkNotNull(response.redirectedUrl).removePrefix("pokeailday://auth/callback?")
            }

            fun googleResponse(
                nonce: String,
                audience: String = google.clientId,
                issuer: String = "https://accounts.google.com",
                expiry: Long = 300,
                signer: RSASSASigner = RSASSASigner(key),
            ) {
                val claims =
                    JWTClaimsSet
                        .Builder()
                        .subject("12345")
                        .issuer(issuer)
                        .audience(audience)
                        .issueTime(Date.from(Instant.now().minusSeconds(600)))
                        .expirationTime(Date.from(Instant.now().plusSeconds(expiry)))
                        .claim("nonce", nonce)
                        .build()
                val jwt = SignedJWT(JWSHeader(JWSAlgorithm.RS256), claims)
                jwt.sign(signer)
                upstream
                    .expect(requestTo("https://oauth2.googleapis.com/token"))
                    .andRespond(withSuccess("""{"id_token":"${jwt.serialize()}"}""", MediaType.APPLICATION_JSON))
            }

            val request = begin("google")
            assertEquals("openid", request.getValue("scope"))
            val state = request.getValue("state")
            assertEquals("error=invalid_state", finish("github", state))
            googleResponse(request.getValue("nonce"))
            val code = finish("google", state).removePrefix("code=")
            val account = sessions.exchange(code)
            assertEquals(device, sessions.authenticate(account.token)?.deviceId)
            assertThrows(ResponseStatusException::class.java) { sessions.exchange(code) }
            assertEquals("error=invalid_state", finish("google", state))
            upstream.verify()
            upstream.reset()

            upstream
                .expect(requestTo("https://github.com/login/oauth/access_token"))
                .andRespond(withSuccess("""{"access_token":"example"}""", MediaType.APPLICATION_JSON))
            upstream
                .expect(requestTo("https://api.github.com/user"))
                .andExpect(header("Authorization", "Bearer example"))
                .andRespond(withSuccess("""{"id":12345,"login":"trainer"}""", MediaType.APPLICATION_JSON))
            val gitHubCode = finish("github", begin("github").getValue("state")).removePrefix("code=")
            val other = sessions.exchange(gitHubCode)
            assertNotEquals(account.userId, other.userId)
            upstream.verify()
            upstream.reset()

            val again = begin("google")
            googleResponse(again.getValue("nonce"))
            assertEquals(account.userId, sessions.exchange(finish("google", again.getValue("state")).removePrefix("code=")).userId)
            upstream.verify()

            for (invalid in listOf("nonce", "issuer", "audience", "expiry", "signature")) {
                upstream.reset()
                val attempt = begin("google")
                val nonce = attempt.getValue("nonce")
                when (invalid) {
                    "nonce" -> googleResponse("different")
                    "issuer" -> googleResponse(nonce, issuer = "https://other.invalid")
                    "audience" -> googleResponse(nonce, audience = "another-client")
                    "expiry" -> googleResponse(nonce, expiry = -300)
                    "signature" -> googleResponse(nonce, signer = RSASSASigner(RSAKeyGenerator(2048).generate()))
                }
                assertEquals("error=authentication_failed", finish("google", attempt.getValue("state")))
                upstream.verify()
            }
        }

        @Test
        fun `provider cancellation consumes the pending state without exchanging a code`() {
            val state =
                UriComponentsBuilder
                    .fromUriString(start(UUID.randomUUID()))
                    .build()
                    .queryParams
                    .getFirst("state") ?: error("Missing state")
            val response =
                mvc
                    .perform(
                        get("/v1/auth/github/callback")
                            .param("state", state)
                            .param("error", "access_denied"),
                    ).andReturn()
                    .response
            assertEquals("pokeailday://auth/callback?error=access_denied", response.redirectedUrl)
            assertEquals(0, dsl.fetchCount(states))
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
