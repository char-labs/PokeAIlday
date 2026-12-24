package com.pokeailday.identity.infrastructure.persistence

import com.pokeailday.identity.application.port.LoginAttempt
import com.pokeailday.identity.application.port.PendingLogin
import com.pokeailday.identity.application.port.ProviderFlow
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.http.HttpStatus
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.transaction.annotation.Transactional
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.server.ResponseStatusException
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.time.Instant
import java.util.UUID
import java.util.concurrent.Callable
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest
@ActiveProfiles("test")
class LinkedIdentityIntegrationTest
    @Autowired
    constructor(
        private val repository: JooqIdentityRepository,
        private val tx: TransactionTemplate,
        private val dsl: DSLContext,
    ) {
        private fun session(user: UUID): UUID {
            val token = UUID.randomUUID().toString()
            repository.insertSession(user, UUID.randomUUID(), "Mac", token, Instant.now().plusSeconds(300))
            return repository.authenticate(token)!!.sessionId
        }

        private fun flow(session: UUID? = null): ProviderFlow {
            val device = UUID.randomUUID()
            val attempt = LoginAttempt(device, "Mac", "challenge", "client-state", session?.let { "google" }, session)
            return ProviderFlow("google", attempt, device, "Mac", "pokeailday://auth/callback", "nonce")
        }

        @Test
        @Transactional
        fun `Google and GitHub subjects never merge without an explicit active session`() {
            val original = repository.upsertGitHubUser(10L, "old")
            val independent = repository.resolveIdentity("google", "10", null, null)
            assertNotEquals(original, independent)
            val googleProfile = repository.profiles(setOf(independent)).getValue(independent)
            assertNull(googleProfile.githubLogin)
            assertEquals(listOf("google"), googleProfile.providers)
            val link = session(original)
            assertEquals(original, repository.resolveIdentity("google", "different", null, link))
            assertEquals(original, repository.resolveIdentity("google", "different", null, null))
            assertEquals(original, repository.resolveIdentity("github", "10", "renamed", link))
            val profile = repository.profiles(setOf(original)).getValue(original)
            assertEquals("renamed", profile.githubLogin)
            assertEquals(listOf("github", "google"), profile.providers)
            assertEquals(independent, repository.resolveIdentity("github", "11", "new", session(independent)))
            assertEquals(independent, repository.upsertGitHubUser(11, "renamed-again"))
        }

        @Test
        @Transactional
        fun `linking never replaces a provider or reassigns another user and rejects logout`() {
            val user = repository.upsertGitHubUser(12, "one")
            val other = repository.resolveIdentity("google", "other", null, null)
            val link = session(user)
            val replacement =
                assertThrows(ResponseStatusException::class.java) {
                    repository.resolveIdentity("github", "13", "replacement", link)
                }
            assertEquals(HttpStatus.CONFLICT, replacement.statusCode)
            val reassignment =
                assertThrows(ResponseStatusException::class.java) {
                    repository.resolveIdentity("google", "other", null, link)
                }
            assertEquals(HttpStatus.CONFLICT, reassignment.statusCode)
            repository.revokeSession(link)
            val revoked =
                assertThrows(ResponseStatusException::class.java) {
                    repository.resolveIdentity("google", "late", null, link)
                }
            assertEquals(HttpStatus.UNAUTHORIZED, revoked.statusCode)
            assertEquals(other, repository.resolveIdentity("google", "other", null, null))
            assertEquals(listOf("github"), repository.profiles(setOf(user)).getValue(user).providers)
        }

        @Test
        @Transactional
        fun `tickets share capacity with legacy states and cannot cross stages or replay`() {
            val flow = flow()
            val pending = PendingLogin(flow, "sub", null)
            repository.insertOAuthState("legacy", flow.deviceId, "Mac", "web", Instant.now().plusSeconds(60))
            repository.putAttempt("first", flow.attempt!!)
            repository.putFlow("second", flow)
            repository.putPending("third", pending)
            assertFalse(repository.hasOAuthStateCapacity(4))
            assertTrue(repository.hasOAuthStateCapacity(5))
            assertNull(repository.takePending("first"))
            assertEquals(flow.attempt, repository.takeAttempt("first"))
            assertEquals(flow, repository.takeFlow("second"))
            assertEquals(pending, repository.takePending("third"))
            assertNull(repository.takeAttempt("first"))
            assertNull(repository.takeFlow("second"))
            assertNull(repository.takePending("third"))
            assertTrue(repository.hasOAuthStateCapacity(2))
            repository.putPending("expired", pending)
            dsl
                .update(table(name("login_tickets")))
                .set(field(name("expires_at"), SQLDataType.INSTANT), Instant.EPOCH)
                .execute()
            assertNull(repository.takePending("expired"))
            repository.deleteExpiredOAuthStates()
            assertTrue(repository.hasOAuthStateCapacity(2))
        }

        @Test
        @Transactional
        fun `withdrawal invalidates linking and pending login on an unfamiliar device`() {
            val user = repository.resolveIdentity("google", "deleted", null, null)
            repository.putFlow("link", flow(session(user)))
            repository.putPending("other-device", PendingLogin(flow(), "deleted", null))
            repository.putPending("in-flight", PendingLogin(flow(), "deleted", null))
            val consumed = repository.takePending("in-flight")!!
            assertEquals(user, consumed.existingOwner)
            val unrelated = PendingLogin(flow(), "retained", null)
            repository.putPending("unrelated", unrelated)
            repository.deleteAccount(user)
            assertNull(repository.takeFlow("link"))
            assertNull(repository.takePending("other-device"))
            assertEquals(unrelated, repository.takePending("unrelated"))
            val failure =
                assertThrows(ResponseStatusException::class.java) {
                    repository.resolveIdentity("google", consumed.subject, null, null, consumed.existingOwner)
                }
            assertEquals(HttpStatus.UNAUTHORIZED, failure.statusCode)
            assertNotEquals(user, repository.resolveIdentity("google", "deleted", null, null))
        }

        @Test
        fun `concurrent links for the same subject yield one owner and one conflict`() {
            val users = listOf(repository.upsertGitHubUser(20, "first"), repository.upsertGitHubUser(21, "second"))
            val sessions = users.map(::session)
            val gate = CountDownLatch(1)
            val results =
                Executors.newFixedThreadPool(2).use { pool ->
                    val futures =
                        sessions.map { current ->
                            pool.submit(
                                Callable {
                                    gate.await(10, TimeUnit.SECONDS)
                                    try {
                                        tx.execute { repository.resolveIdentity("google", "one-owner", null, current) }
                                    } catch (failure: ResponseStatusException) {
                                        assertEquals(HttpStatus.CONFLICT, failure.statusCode)
                                        null
                                    }
                                },
                            )
                        }
                    gate.countDown()
                    futures.mapNotNull { it.get(15, TimeUnit.SECONDS) }
                }
            val owner = results.single()
            assertTrue(owner in users)
            assertEquals(owner, repository.resolveIdentity("google", "one-owner", null, null))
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
