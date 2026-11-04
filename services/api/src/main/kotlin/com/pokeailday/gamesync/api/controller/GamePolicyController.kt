package com.pokeailday.gamesync.api.controller

import com.pokeailday.gamesync.api.response.GamePolicyResponse
import com.pokeailday.gamesync.application.GamePolicyService
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController

@RestController
@RequestMapping("/v1/game-policy")
class GamePolicyController(
    private val policy: GamePolicyService,
) {
    @GetMapping
    fun get(): GamePolicyResponse = policy.response()
}
