package com.pokeailday.matchmaking.api.response
import java.util.UUID

data class InvitationInboxResponse(
    val userId: UUID,
    val invitations: List<BattleInvitationResponse>,
)
