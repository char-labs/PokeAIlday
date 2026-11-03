package com.pokeailday.gamesync

import com.pokeailday.gamesync.application.GamePolicyService
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController

data class RosterPolicyResponse(val maximumPokemonCount: Int)
data class GamePolicyResponse(val policyVersion: Int, val roster: RosterPolicyResponse)

@RestController
@RequestMapping("/v1/game-policy")
class GamePolicyController(private val policy: GamePolicyService) {
    @GetMapping
    fun get(): GamePolicyResponse = policy.response()
}
