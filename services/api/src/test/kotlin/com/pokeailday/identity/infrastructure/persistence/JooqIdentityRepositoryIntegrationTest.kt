package com.pokeailday.identity.infrastructure.persistence

import com.pokeailday.identity.application.LoginGrant
import com.pokeailday.identity.application.OAuthAttempt
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.transaction.annotation.Transactional
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.time.Instant
import java.util.UUID

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest
@ActiveProfiles("test")
@Transactional
class JooqIdentityRepositoryIntegrationTest
    @Autowired
    constructor(
        private val repository: JooqIdentityRepository,
    ) {
        @Test
        fun `login codes and OAuth states are consumed once and reject expired records`() {
            val user = checkNotNull(repository.upsertUser("github", "code-owner", "Mac"))
            val device = UUID.randomUUID()
            val future = Instant.now().plusSeconds(600)
            val past = Instant.now().minusSeconds(600)
            repository.insertLoginCode("valid-code", user, device, "Mac", future)
            repository.insertLoginCode("expired-code", user, device, "Mac", past)
            assertEquals(LoginGrant(user, device, "Mac", null), repository.consumeLoginCode("valid-code"))
            assertNull(repository.consumeLoginCode("valid-code"))
            assertNull(repository.consumeLoginCode("expired-code"))
            assertNull(repository.consumeLoginCode("missing-code"))

            repository.insertOAuthState("github", "valid-state", device, "Mac", "pokeailday://auth/callback", future)
            repository.insertOAuthState("github", "expired-state", device, "Mac", "pokeailday://auth/callback", past)
            assertEquals(
                OAuthAttempt(device, "Mac", "pokeailday://auth/callback"),
                repository.consumeOAuthState("github", "valid-state"),
            )
            assertNull(repository.consumeOAuthState("github", "valid-state"))
            assertNull(repository.consumeOAuthState("github", "expired-state"))
            assertNull(repository.consumeOAuthState("github", "missing-state"))
        }

        @Test
        fun `sessions authenticate only active tokens and revoke atomically`() {
            val user = UUID.randomUUID()
            val device = UUID.randomUUID()
            repository.insertSession(user, device, "Mac", "valid-token", Instant.now().plusSeconds(600))
            repository.insertSession(user, device, "Old Mac", "expired-token", Instant.now().minusSeconds(600))
            val principal = repository.authenticate("valid-token")!!
            assertEquals(user, principal.userId)
            assertEquals(device, principal.deviceId)
            assertEquals("Mac", repository.deviceName(principal.sessionId))
            repository.touch(principal.sessionId)
            assertEquals(listOf(device), repository.sessions(user).map { it.deviceId })
            assertNull(repository.authenticate("expired-token"))
            assertNull(repository.authenticate("missing-token"))
            assertFalse(repository.revokeToken(principal.sessionId, "incorrect-token"))
            assertNotNull(repository.authenticate("valid-token"))
            assertTrue(repository.revokeToken(principal.sessionId, "valid-token"))
            assertFalse(repository.revokeToken(principal.sessionId, "valid-token"))
            assertNull(repository.authenticate("valid-token"))
            assertTrue(repository.sessions(user).isEmpty())
        }

        @Test
        fun `session listing selects most recently active token per device and enforces owner on device revocation`() {
            val user = UUID.randomUUID()
            val device = UUID.randomUUID()
            val otherDevice = UUID.randomUUID()
            val future = Instant.now().plusSeconds(600)
            repository.insertSession(user, device, "Mac", "older-token", future)
            repository.insertSession(user, device, "Mac", "newer-token", future)
            repository.insertSession(user, otherDevice, "Second Mac", "other-device-token", future)
            val latest = repository.authenticate("newer-token")!!
            repository.touch(latest.sessionId)
            val listed = repository.sessions(user)
            assertEquals(setOf(device, otherDevice), listed.map { it.deviceId }.toSet())
            assertEquals(2, listed.size)
            assertEquals(0, repository.revokeDevice(UUID.randomUUID(), device))
            assertEquals(2, repository.revokeDevice(user, device))
            assertNull(repository.authenticate("older-token"))
            assertNull(repository.authenticate("newer-token"))
            val other = repository.authenticate("other-device-token")!!
            repository.revokeSession(other.sessionId)
            assertTrue(repository.sessions(user).isEmpty())
        }

        @Test
        fun `GitHub user upsert keeps the original internal identity`() {
            val githubId = 987654321L
            val initial = repository.upsertUser("github", githubId.toString(), "original-login")
            val updated = repository.upsertUser("github", githubId.toString(), "renamed-login")
            assertEquals(initial, updated)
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
