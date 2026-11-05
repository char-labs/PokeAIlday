package com.pokeailday.matchmaking.api.response
import com.pokeailday.matchmaking.domain.InvitationStatus
import java.time.Instant
import java.util.UUID

data class BattleInvitationResponse(
    val id: UUID,
    val senderId: UUID,
    val recipientId: UUID,
    val senderName: String,
    val recipientName: String,
    val status: InvitationStatus,
    val createdAt: Instant,
    val expiresAt: Instant,
)
