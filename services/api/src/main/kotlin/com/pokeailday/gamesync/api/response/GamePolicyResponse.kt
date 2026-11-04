package com.pokeailday.gamesync.api.response

data class GamePolicyResponse(
    val policyVersion: Int,
    val roster: RosterPolicyResponse,
)
