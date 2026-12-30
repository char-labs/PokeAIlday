package com.pokeailday.identity.infrastructure.persistence

import com.pokeailday.identity.DeviceSessionFilter
import com.pokeailday.identity.api.controller.OAuthController
import com.pokeailday.identity.api.controller.ProviderLinkController
import com.pokeailday.identity.api.response.DeviceSessionResponse
import com.pokeailday.identity.application.AccountDeletionService
import com.pokeailday.identity.application.DeviceSessionService
import com.pokeailday.identity.application.OAuthIdentity
import com.pokeailday.identity.application.OAuthService
import com.pokeailday.identity.application.OAuthStrategy
import com.pokeailday.identity.application.TokenHash
import org.jooq.DSLContext
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotEquals
import org.junit.jupiter.api.Assertions.assertThrows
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
import org.springframework.test.web.servlet.setup.MockMvcBuilders
import org.springframework.test.web.servlet.setup.StandaloneMockMvcBuilder
import org.springframework.transaction.PlatformTransactionManager
import org.springframework.web.server.ResponseStatusException
import org.springframework.web.util.UriComponentsBuilder
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import tools.jackson.databind.ObjectMapper
import java.time.Instant
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest
@ActiveProfiles("test")
class ProviderLinkIntegrationTest
    @Autowired
    constructor(
        private val repository: JooqIdentityRepository,
        private val sessions: DeviceSessionService,
        private val deletion: AccountDeletionService,
        private val mapper: ObjectMapper,
        private val dsl: DSLContext,
        private val manager: PlatformTransactionManager,
        filter: DeviceSessionFilter,
    ) {
        private val inFlight = CountDownLatch(1)
        private val finishCallback = CountDownLatch(1)

        private fun strategy(
            name: String,
            configured: Boolean = true,
        ) = object : OAuthStrategy {
            override val provider = name
            override val clientId = "test"
            override val callbackUrl = "https://test.invalid/v1/auth/$name/callback"
            override val hasSecret = configured

            override fun authorizationUrl(state: String) = "https://test.invalid/?state=$state"

            override fun authenticate(
                code: String,
                state: String,
            ): OAuthIdentity {
                if (code == "paused-link") {
                    inFlight.countDown()
                    check(finishCallback.await(10, TimeUnit.SECONDS))
                }
                return OAuthIdentity(code, if (provider == "github") "trainer-$code" else null)
            }
        }

        private val oauth = OAuthService(repository, listOf(strategy("github"), strategy("google")), manager)
        private val mvc =
            MockMvcBuilders
                .standaloneSetup(OAuthController(oauth), ProviderLinkController(oauth))
                .addFilters<StandaloneMockMvcBuilder>(filter)
                .build()

        private fun loginCode(
            provider: String,
            subject: String,
        ): String {
            val url = oauth.start(provider, UUID.randomUUID(), "Mac", "pokeailday://auth/callback")
            val redirect = oauth.callback(provider, subject, url.substringAfter("state="))
            return redirect.substringAfter("?code=")
        }

        private fun login(
            provider: String,
            subject: String,
        ): DeviceSessionResponse = sessions.exchange(loginCode(provider, subject))

        private fun start(
            token: String,
            provider: String,
            status: Int = 200,
        ): String {
            val response =
                mvc
                    .perform(post("/v1/auth/$provider/link/start").header("Authorization", "Bearer $token"))
                    .andReturn()
                    .response
            assertEquals(status, response.status)
            if (status != 200) return ""
            val url = mapper.readTree(response.contentAsString).path("authorizationUrl").asString()
            return UriComponentsBuilder
                .fromUriString(url)
                .build()
                .queryParams
                .getFirst("state") ?: error("No state")
        }

        private fun proof(
            token: String,
            provider: String,
            subject: String,
        ): String {
            val state = start(token, provider)
            val response =
                mvc
                    .perform(get("/v1/auth/$provider/callback").param("code", subject).param("state", state))
                    .andReturn()
                    .response
            assertEquals(302, response.status)
            val redirect = checkNotNull(response.redirectedUrl)
            check(redirect.startsWith("pokeailday://auth/callback?linkCode="))
            assertEquals("pokeailday://auth/callback?error=invalid_state", oauth.callback(provider, subject, state))
            return redirect.substringAfter("?linkCode=")
        }

        private fun confirm(
            token: String,
            provider: String,
            code: String,
        ) = mvc
            .perform(
                post("/v1/auth/$provider/link/confirm")
                    .header("Authorization", "Bearer $token")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content("""{"linkCode":"$code"}"""),
            ).andReturn()
            .response.status

        @Test
        fun `both directions preserve game owner nickname and existing save without issuing a login code`() {
            for ((first, second) in listOf("github" to "google", "google" to "github")) {
                val subject = UUID.randomUUID().toString()
                val account = login(first, subject)
                val id = account.userId
                val before = repository.profiles(setOf(id))
                dsl.execute("INSERT INTO game_saves(user_id,version,schema_version,state) VALUES (?,7,1,'{}'::jsonb)", id)
                val code = proof(account.token, second, subject)
                assertThrows(ResponseStatusException::class.java) { sessions.exchange(code) }
                assertEquals(listOf(first), repository.linkedProviders(id))
                assertEquals(400, confirm(login(first, subject).token, second, code))
                assertEquals(400, confirm(account.token, first, code))
                assertEquals(204, confirm(account.token, second, code))
                assertEquals(400, confirm(account.token, second, code))
                start(account.token, second, 409)
                val listed =
                    mvc
                        .perform(get("/v1/auth/providers").header("Authorization", "Bearer ${account.token}"))
                        .andReturn()
                        .response
                assertEquals("""["github","google"]""", listed.contentAsString)
                assertEquals(id, login(first, subject).userId)
                val other = login(second, subject)
                assertEquals(id, other.userId)
                assertEquals(before, repository.profiles(setOf(id)))
                assertEquals(7, dsl.fetchOne("SELECT version FROM game_saves WHERE user_id = ?", other.userId)!!.get(0, Int::class.java))
                deletion.delete(sessions.authenticate(account.token)!!)
                assertEquals(emptyList<String>(), repository.linkedProviders(id))
                assertEquals(null, sessions.authenticate(other.token))
            }
        }

        @Test
        fun `existing accounts are not merged and a conflicting proof is consumed`() {
            val a = login("github", "first")
            val b = login("google", "second")
            val code = proof(a.token, "google", "second")
            assertEquals(409, confirm(a.token, "google", code))
            assertEquals(400, confirm(a.token, "google", code))
            assertNotEquals(a.userId, b.userId)
            assertEquals(b.userId, login("google", "second").userId)
            assertEquals(listOf("github"), repository.linkedProviders(a.userId))
        }

        @Test
        fun `only recent active sign in can link and expired proofs cannot be confirmed`() {
            val anonymous = mvc.perform(post("/v1/auth/google/link/start")).andReturn()
            assertEquals(401, anonymous.response.status)
            val a = login("github", "old")
            val principal = sessions.authenticate(a.token)!!
            val expired = proof(a.token, "google", "expired")
            dsl.execute("UPDATE provider_link_codes SET expires_at=now() WHERE code_hash=?", TokenHash.sha256(expired))
            assertEquals(400, confirm(a.token, "google", expired))
            val state = start(a.token, "google")
            val pending = proof(a.token, "google", "pending")
            dsl.execute("UPDATE device_sessions SET login_verified_at=now()-interval '11 min' WHERE id=?", principal.sessionId)
            start(a.token, "google", 403)
            val refreshed = sessions.refresh(a.token, principal)
            start(refreshed.token, "google", 403)
            assertEquals(401, confirm(a.token, "google", pending))
            assertEquals(400, confirm(refreshed.token, "google", pending))
            assertEquals("pokeailday://auth/callback?error=invalid_state", oauth.callback("google", "new", state))
            deletion.delete(sessions.authenticate(refreshed.token)!!)
            assertEquals(0, dsl.fetchOne("SELECT count(*) FROM provider_link_codes WHERE user_id=?", a.userId)!!.get(0, Int::class.java))
        }

        @Test
        fun `a second pending approval cannot overwrite the first provider or revive a deleted account`() {
            val a = login("github", "pending-approvals")
            val first = proof(a.token, "google", "selected")
            val second = proof(a.token, "google", "not-selected")
            val state = start(a.token, "google")
            assertEquals(204, confirm(a.token, "google", first))
            assertEquals(409, confirm(a.token, "google", second))
            assertEquals(a.userId, login("google", "selected").userId)
            assertNotEquals(a.userId, login("google", "not-selected").userId)
            deletion.delete(sessions.authenticate(a.token)!!)
            assertEquals("pokeailday://auth/callback?error=invalid_state", oauth.callback("google", "late", state))
        }

        @Test
        fun `two accounts racing for one provider identity cannot both attach it`() {
            val accounts = listOf(login("github", "race-a"), login("github", "race-b"))
            val codes = accounts.map { proof(it.token, "google", "contested") }
            val gate = CountDownLatch(1)
            val pool = Executors.newFixedThreadPool(2)
            try {
                val futures =
                    accounts.mapIndexed { index, account ->
                        pool.submit<Int> {
                            gate.await(5, TimeUnit.SECONDS)
                            confirm(account.token, "google", codes[index])
                        }
                    }
                gate.countDown()
                val results = futures.map { it.get(10, TimeUnit.SECONDS) }
                assertEquals(listOf(204, 409), results.sorted())
                assertEquals(accounts[results.indexOf(204)].userId, login("google", "contested").userId)
            } finally {
                pool.shutdownNow()
            }
        }

        private fun unlink(
            token: String,
            provider: String,
        ) = mvc
            .perform(delete("/v1/auth/providers/$provider").header("Authorization", "Bearer $token"))
            .andReturn()
            .response.status

        @Test
        fun `the last provider stays usable and removing an absent provider does not change the owner`() {
            val anonymous = mvc.perform(delete("/v1/auth/providers/github")).andReturn()
            assertEquals(401, anonymous.response.status)
            for (provider in listOf("github", "google")) {
                val account = login(provider, "only")
                val missing = if (provider == "github") "google" else "github"
                assertEquals(404, unlink(account.token, missing))
                assertEquals(404, unlink(account.token, "unknown"))
                assertEquals(409, unlink(account.token, provider))
                assertEquals(listOf(provider), repository.linkedProviders(account.userId))
                assertEquals(account.userId, sessions.authenticate(account.token)?.userId)
                assertEquals(account.userId, login(provider, "only").userId)
            }
        }

        @Test
        fun `unlink revokes only affected grants and allows explicit relinking without touching saves`() {
            for ((first, second) in listOf("github" to "google", "google" to "github")) {
                val subject = UUID.randomUUID().toString()
                val original = login(first, subject)
                val owner = original.userId
                val outsider = login(first, UUID.randomUUID().toString())
                val display = repository.profiles(setOf(owner))
                dsl.execute("INSERT INTO game_saves(user_id,version,schema_version,state) VALUES (?,9,1,'{}'::jsonb)", owner)
                val stale = proof(original.token, second, "not-selected")
                assertEquals(204, confirm(original.token, second, proof(original.token, second, subject)))
                val kept = login(second, subject)
                val rotated = sessions.refresh(original.token, sessions.authenticate(original.token)!!)
                val oldCode = loginCode(first, subject)
                val keptCode = loginCode(second, subject)
                repository.insertSession(owner, UUID.randomUUID(), "legacy", TokenHash.sha256(subject), Instant.now().plusSeconds(60))
                assertEquals(403, unlink(rotated.token, first))
                assertEquals(204, unlink(kept.token, first))
                assertEquals(null, sessions.authenticate(rotated.token))
                assertEquals(null, sessions.authenticate(subject))
                assertEquals(owner, sessions.authenticate(kept.token)?.userId)
                assertEquals(outsider.userId, sessions.authenticate(outsider.token)?.userId)
                assertThrows(ResponseStatusException::class.java) { sessions.exchange(oldCode) }
                assertEquals(owner, sessions.exchange(keptCode).userId)
                assertEquals(404, unlink(kept.token, first))
                assertEquals(409, unlink(kept.token, second))
                assertEquals(listOf(second), repository.linkedProviders(owner))
                assertEquals(display, repository.profiles(setOf(owner)))
                assertEquals(second, dsl.fetchOne("SELECT primary_provider FROM app_users WHERE id=?", owner)!!.get(0))
                assertEquals(9, dsl.fetchOne("SELECT version FROM game_saves WHERE user_id=?", owner)!!.get(0, Int::class.java))
                assertEquals(204, confirm(kept.token, first, proof(kept.token, first, subject)))
                assertEquals(owner, login(first, subject).userId)
                assertEquals(204, unlink(kept.token, second))
                assertEquals(null, sessions.authenticate(kept.token))
                assertNotEquals(owner, login(second, subject).userId)
                assertEquals(400, confirm(login(first, subject).token, second, stale))
            }
        }

        @Test
        fun `expired recent login and disabled fallback leave both providers intact`() {
            val initial = login("github", "fallback")
            assertEquals(204, confirm(initial.token, "google", proof(initial.token, "google", "fallback")))
            val principal = sessions.authenticate(initial.token)!!
            val disabled = OAuthService(repository, listOf(strategy("github"), strategy("google", false)), manager)
            val failure = assertThrows(ResponseStatusException::class.java) { disabled.unlink("github", principal) }
            assertEquals(503, failure.statusCode.value())
            dsl.execute("UPDATE device_sessions SET login_verified_at=now()-interval '11 min' WHERE id=?", principal.sessionId)
            assertEquals(403, unlink(initial.token, "github"))
            assertEquals(listOf("github", "google"), repository.linkedProviders(initial.userId))
            assertEquals(initial.userId, sessions.authenticate(initial.token)?.userId)
        }

        @Test
        fun `unlink cancels pending proofs and callbacks already talking to the provider`() {
            val original = login("github", "in-flight")
            val token = original.token
            val stale = proof(token, "google", "stale")
            val waiting = start(token, "google")
            val state = start(token, "google")
            val pool = Executors.newSingleThreadExecutor()
            try {
                val callback = pool.submit<String> { oauth.callback("google", "paused-link", state) }
                check(inFlight.await(5, TimeUnit.SECONDS))
                assertEquals(204, confirm(token, "google", proof(token, "google", "selected-for-unlink")))
                assertEquals(204, unlink(token, "google"))
                finishCallback.countDown()
                val invalid = "pokeailday://auth/callback?error=invalid_state"
                assertEquals(invalid, callback.get(10, TimeUnit.SECONDS))
                assertEquals(invalid, oauth.callback("google", "late", waiting))
                assertEquals(400, confirm(token, "google", stale))
                assertEquals(listOf("github"), repository.linkedProviders(original.userId))
            } finally {
                finishCallback.countDown()
                pool.shutdownNow()
            }
        }

        @Test
        fun `concurrent unlink from two devices leaves exactly one provider`() {
            val a = login("github", "concurrent-unlink")
            assertEquals(204, confirm(a.token, "google", proof(a.token, "google", "concurrent-unlink")))
            val b = login("google", "concurrent-unlink")
            val gate = CountDownLatch(1)
            val pool = Executors.newFixedThreadPool(2)
            try {
                val requests = listOf(a.token to "github", b.token to "google")
                val futures =
                    requests.map { (token, provider) ->
                        pool.submit<Int> {
                            gate.await(5, TimeUnit.SECONDS)
                            unlink(token, provider)
                        }
                    }
                gate.countDown()
                val results = futures.map { it.get(10, TimeUnit.SECONDS) }
                assertEquals(listOf(204, 409), results.sorted())
                val kept = requests[results.indexOf(409)].second
                assertEquals(listOf(kept), repository.linkedProviders(a.userId))
                assertEquals(a.userId, login(kept, "concurrent-unlink").userId)
            } finally {
                pool.shutdownNow()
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
