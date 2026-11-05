package com.pokeailday.matchmaking.api.request
import com.pokeailday.matchmaking.domain.InvitationStatus

data class RespondInvitationRequest(
    val status: InvitationStatus,
)
