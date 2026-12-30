package com.pokeailday.identity

import com.pokeailday.identity.application.DeviceSessionService
import com.pokeailday.identity.application.LoginGrant
import com.pokeailday.identity.application.TokenHash
import com.pokeailday.identity.application.port.IdentityRepository
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotEquals
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.mockito.Mockito.mock
import org.mockito.Mockito.verify
import org.mockito.Mockito.verifyNoMoreInteractions
import org.mockito.Mockito.`when`
import org.springframework.web.server.ResponseStatusException
import java.time.Instant
import java.util.UUID

class DeviceSessionServiceTest {
    private val repository = mock(IdentityRepository::class.java)
    private val service = DeviceSessionService(repository)

    @Test
    fun `exchange rejects an invalid or consumed login code`() {
        val failure = assertThrows(ResponseStatusException::class.java) { service.exchange("expired") }

        assertEquals(401, failure.statusCode.value())
        verify(repository).consumeLoginCode(TokenHash.sha256("expired"))
    }

    @Test
    fun `exchange returns a fresh thirty day session for the consumed code owner`() {
        val userId = UUID.randomUUID()
        val deviceId = UUID.randomUUID()
        `when`(repository.consumeLoginCode(TokenHash.sha256("one-time-code")))
            .thenReturn(LoginGrant(userId, deviceId, "Mac", "github"))
        val before = Instant.now()

        val result = service.exchange("one-time-code")

        assertEquals(userId, result.userId)
        assertEquals(43, result.token.length)
        assertTrue(result.expiresAt.isAfter(before.plusSeconds(29L * 24 * 60 * 60)))
        val verifiedAt = result.expiresAt.minusSeconds(30L * 24 * 60 * 60)
        assertTrue(!verifiedAt.isBefore(before))
        verify(repository).insertSession(userId, deviceId, "Mac", TokenHash.sha256(result.token), result.expiresAt, verifiedAt, "github")
    }

    @Test
    fun `refresh cannot rotate a previously authenticated session for a deleted account`() {
        val principal = AuthenticatedDevice(UUID.randomUUID(), UUID.randomUUID(), UUID.randomUUID())

        val failure = assertThrows(ResponseStatusException::class.java) { service.refresh("old-token", principal) }

        assertEquals(401, failure.statusCode.value())
        verify(repository).lockExistingAccount(principal.userId)
        verifyNoMoreInteractions(repository)
    }

    @Test
    fun `refresh rejects a token that no longer owns the session`() {
        val principal = AuthenticatedDevice(UUID.randomUUID(), UUID.randomUUID(), UUID.randomUUID())
        `when`(repository.lockExistingAccount(principal.userId)).thenReturn(true)

        val failure = assertThrows(ResponseStatusException::class.java) { service.refresh("old-token", principal) }

        assertEquals(401, failure.statusCode.value())
        verify(repository).revokeToken(principal.sessionId, TokenHash.sha256("old-token"))
    }

    @Test
    fun `refresh rotates token and retains user and device identity`() {
        val principal = AuthenticatedDevice(UUID.randomUUID(), UUID.randomUUID(), UUID.randomUUID())
        `when`(repository.lockExistingAccount(principal.userId)).thenReturn(true)
        `when`(repository.revokeToken(principal.sessionId, TokenHash.sha256("old-token"))).thenReturn(true)
        `when`(repository.deviceName(principal.sessionId)).thenReturn("MacBook")

        val result = service.refresh("old-token", principal)

        assertNotEquals("old-token", result.token)
        assertEquals(principal.userId, result.userId)
        verify(repository).insertSession(
            principal.userId,
            principal.deviceId,
            "MacBook",
            TokenHash.sha256(result.token),
            result.expiresAt,
        )
    }
}
