package com.pokeaildaytests.integration.gamesync

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.gamesync.api.controller.CloudProfileController
import com.pokeailday.identity.DeviceSessionFilter
import com.pokeailday.identity.api.controller.DeviceSessionController
import com.pokeailday.identity.api.controller.GitHubOAuthController
import com.pokeailday.identity.application.TokenHash
import com.pokeailday.identity.application.port.IdentityRepository
import org.jooq.DSLContext
import org.jooq.impl.DSL.table
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.http.MediaType
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put
import org.springframework.test.web.servlet.setup.MockMvcBuilders
import org.springframework.test.web.servlet.setup.StandaloneMockMvcBuilder
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import tools.jackson.databind.ObjectMapper
import java.time.Instant
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(
    classes = [PokeAIldayApplication::class],
    properties = [
        "pokeailday.github.client-id=dummy-id",
        "pokeailday.github.client-secret=dummy-secret",
        "pokeailday.github.callback-url=https://oauth-test.invalid/v1/auth/github/callback",
        "pokeailday.github.web-login-enabled=true",
    ],
)
@ActiveProfiles("test")
class CloudProfileIntegrationTest
    @Autowired
    constructor(
        profiles: CloudProfileController,
        sessions: DeviceSessionController,
        github: GitHubOAuthController,
        filter: DeviceSessionFilter,
        private val identity: IdentityRepository,
        private val dsl: DSLContext,
        private val mapper: ObjectMapper,
    ) {
        private val mvc = MockMvcBuilders.standaloneSetup(profiles, sessions, github).addFilters<StandaloneMockMvcBuilder>(filter).build()
        private val owner = identity.upsertGitHubUser(UUID.randomUUID().leastSignificantBits.ushr(1), "cloud-test")
        private val bearer = signIn(owner)
        private val dashboard = """{"template":"compact","alignment":"left"}"""

        private fun signIn(id: UUID): String {
            val token = UUID.randomUUID().toString()
            identity.insertSession(id, UUID.randomUUID(), "Mac", TokenHash.sha256(token), Instant.now().plusSeconds(120))
            return "Bearer $token"
        }

        private fun write(
            version: Int,
            money: Int,
            token: String = bearer,
            extra: String = "",
        ) = mvc
            .perform(
                put("/v1/cloud/save")
                    .header("Authorization", token)
                    .contentType(MediaType.APPLICATION_JSON)
                    .content(
                        """{"expectedVersion":$version,"schemaVersion":1,"state":{"money":$money,"pokemon":[],"encounterXP":1$extra}}""",
                    ),
            ).andReturn()
            .response

        private fun read(
            path: String,
            token: String = bearer,
        ) = mvc.perform(get("/v1/cloud/$path").header("Authorization", token)).andReturn().response

        @Test
        fun `two devices race on the same base without clobbering either the winner or legacy data`() {
            assertEquals(
                401,
                mvc
                    .perform(get("/v1/cloud/save"))
                    .andReturn()
                    .response.status,
            )
            assertEquals(404, read("save").status)
            val other = signIn(owner)
            val start = CountDownLatch(1)
            val responses =
                Executors.newFixedThreadPool(2).use { executor ->
                    val writes =
                        listOf(bearer, other).mapIndexed { index, token ->
                            executor.submit<Pair<Int, String>> {
                                start.await()
                                val response = write(0, index, token)
                                response.status to response.contentAsString
                            }
                        }
                    start.countDown()
                    writes.map { it.get() }
                }
            assertEquals(listOf(200, 409), responses.map { it.first }.sorted())
            val save = mapper.readTree(read("save").contentAsString)
            assertEquals(1, save.path("version").asInt())
            for ((_, body) in responses) assertEquals(save, mapper.readTree(body))
            val replay = write(0, save.path("state").path("money").asInt())
            assertEquals(save, mapper.readTree(replay.contentAsString))
            assertEquals(0, dsl.fetchCount(table("game_saves")))
        }

        @Test
        fun `private projection rejects activity and nested counters before committing`() {
            for (extra in listOf(
                ""","processedTokens":5""",
                ""","trainer":{"analyticsProfile":{}}""",
                ""","egg":{"processedTokenCount":3}""",
                ""","linkBattleRecords":[]""",
                ""","serverAuthority":true""",
                ""","battle":{"prompt":"never"}""",
                ""","storage":{"boxes":[]}""",
            )) {
                assertEquals(400, write(0, 0, extra = extra).status)
            }
            assertEquals(404, read("save").status)
            assertEquals(200, write(0, 1, extra = ""","egg":{"remainingTokens":10},"centerHealTokens":15""").status)
        }

        @Test
        fun `last five revisions and preferences belong only to the owner and disappear on withdrawal`() {
            val stranger = signIn(identity.upsertGitHubUser(103, "stranger"))
            repeat(6) { assertEquals(200, write(it, it).status) }
            assertEquals(404, read("save?version=1").status)
            assertEquals(200, read("save?version=2").status)
            assertEquals(404, read("save", stranger).status)
            val response =
                mvc
                    .perform(
                        put(
                            "/v1/cloud/dashboard",
                        ).header("Authorization", bearer).contentType(MediaType.APPLICATION_JSON).content(dashboard),
                    ).andReturn()
                    .response
            assertEquals(200, response.status)
            assertEquals(mapper.readTree(dashboard), mapper.readTree(read("dashboard").contentAsString))
            assertEquals("classic", mapper.readTree(read("dashboard", stranger).contentAsString).path("template").asString())
            assertEquals(
                204,
                mvc
                    .perform(delete("/v1/auth/account").header("Authorization", bearer))
                    .andReturn()
                    .response.status,
            )
            assertEquals(401, read("save").status)
            assertEquals(200, read("account", stranger).status)
            for (table in listOf("cloud_save_versions", "cloud_dashboard_preferences")) {
                assertEquals(0, dsl.fetchOne("SELECT count(*) FROM $table WHERE user_id = ?", owner)!!.get(0, Int::class.java))
            }
        }

        @Test
        fun `history counts finished outcomes independently of private local game achievements`() {
            val other = identity.upsertGitHubUser(301, "other")
            for ((status, winner) in listOf("VOID" to null, "FINISHED" to owner, "FINISHED" to other, "FINISHED" to null)) {
                dsl.execute(
                    """INSERT INTO pvp_matches(id,first_owner,second_owner,status,state,next_check_at)
                    VALUES (?,?,?,?,?::jsonb,CURRENT_TIMESTAMP)""",
                    UUID.randomUUID(),
                    owner,
                    other,
                    status,
                    mapper.writeValueAsString(mapOf("winner" to winner)),
                )
            }
            assertEquals(200, write(0, 0, extra = ""","rematchWins":{"a":1,"b":2},"leagueWins":10""").status)
            assertEquals(
                mapper.readTree("""{"onlineWins":1,"onlineLosses":1,"onlineDraws":1,"rematchWins":2,"leagueWins":10}"""),
                mapper.readTree(read("history").contentAsString),
            )
        }

        @Test
        fun `web authorization requires the initiating device and is limited to dashboard actions`() {
            val device = UUID.randomUUID()
            val code = "web." + UUID.randomUUID()
            val start = "/v1/auth/github/start?deviceId=$device&deviceName=Web&callbackUri="
            assertEquals(
                400,
                mvc
                    .perform(get(start + "https://example.org"))
                    .andReturn()
                    .response.status,
            )
            assertEquals(
                302,
                mvc
                    .perform(get(start + "web-en"))
                    .andReturn()
                    .response.status,
            )
            val authorization = mvc.perform(get(start + "web&format=json")).andReturn().response
            assertEquals(200, authorization.status)
            assertTrue(
                mapper
                    .readTree(
                        authorization.contentAsString,
                    ).path("url")
                    .asString()
                    .startsWith("https://github.com/login/oauth/authorize?"),
            )
            identity.insertLoginCode(TokenHash.sha256(code), owner, device, "Web", Instant.now().plusSeconds(100))

            fun exchange(id: UUID?) =
                mvc
                    .perform(
                        post("/v1/auth/session/exchange")
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(mapper.writeValueAsBytes(mapOf("code" to code, "deviceId" to id))),
                    ).andReturn()
                    .response

            assertEquals(401, exchange(null).status)
            assertEquals(401, exchange(UUID.randomUUID()).status)
            val login = exchange(device)
            assertEquals(200, login.status)
            assertEquals(401, exchange(device).status)
            val token = "Bearer " + mapper.readTree(login.contentAsString).path("token").asString()
            assertTrue(read("account", token).contentAsString.contains("cloud-test"))
            assertEquals(200, read("history", token).status)
            assertEquals(200, read("dashboard", token).status)
            assertEquals(403, read("save", token).status)
            assertEquals(
                403,
                mvc
                    .perform(delete("/v1/auth/account").header("Authorization", token))
                    .andReturn()
                    .response.status,
            )
            assertEquals(
                403,
                mvc
                    .perform(post("/v1/auth/session/refresh").header("Authorization", token))
                    .andReturn()
                    .response.status,
            )
            assertEquals(
                204,
                mvc
                    .perform(delete("/v1/auth/sessions").header("Authorization", token))
                    .andReturn()
                    .response.status,
            )
            assertEquals(401, read("dashboard", token).status)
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
