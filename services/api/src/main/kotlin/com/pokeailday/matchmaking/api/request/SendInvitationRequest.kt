package com.pokeailday.matchmaking.api.request
import java.util.UUID

data class SendInvitationRequest(
    val requestId: UUID,
    val recipientId: UUID,
)
