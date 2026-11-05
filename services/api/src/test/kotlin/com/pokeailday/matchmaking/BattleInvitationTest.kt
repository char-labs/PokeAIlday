package com.pokeailday.matchmaking

import com.pokeailday.matchmaking.domain.BattleInvitation
import com.pokeailday.matchmaking.domain.InvitationStatus
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Test
import java.time.Instant
import java.util.UUID

class BattleInvitationTest {
    @Test
    fun `only recipient accepts and expired or terminal invitations cannot change`() {
        val sender = UUID.randomUUID()
        val recipient = UUID.randomUUID()
        val now = Instant.parse("2026-11-05T00:00:00Z")
        val invitation = BattleInvitation(UUID.randomUUID(), sender, recipient, InvitationStatus.PENDING, now, now.plusSeconds(300))
        assertThrows(IllegalArgumentException::class.java) { invitation.respond(sender, InvitationStatus.ACCEPTED, now) }
        assertEquals(InvitationStatus.ACCEPTED, invitation.respond(recipient, InvitationStatus.ACCEPTED, now).status)
        assertThrows(
            IllegalArgumentException::class.java,
        ) { invitation.respond(recipient, InvitationStatus.ACCEPTED, now.plusSeconds(300)) }
        val cancelled = invitation.respond(sender, InvitationStatus.CANCELLED, now)
        assertThrows(IllegalArgumentException::class.java) { cancelled.respond(recipient, InvitationStatus.ACCEPTED, now) }
        assertEquals(InvitationStatus.EXPIRED, invitation.effectiveStatus(now.plusSeconds(300)))
        assertEquals(InvitationStatus.PENDING, invitation.status)
    }
}
