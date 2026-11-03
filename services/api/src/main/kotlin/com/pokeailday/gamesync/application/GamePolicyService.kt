package com.pokeailday.gamesync.application

import com.pokeailday.gamesync.GamePolicyResponse
import com.pokeailday.gamesync.RosterPolicyResponse
import org.springframework.beans.factory.annotation.Value
import org.springframework.http.HttpStatusCode
import org.springframework.stereotype.Service
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.JsonNode

@Service
class GamePolicyService(
    @Value("\${pokeailday.game-policy.roster.maximum-pokemon-count:6}") private val maximumPokemonCount: Int,
) {
    init {
        require(maximumPokemonCount in 1..6) { "Roster maximum must be between 1 and 6" }
    }

    fun response() = GamePolicyResponse(POLICY_VERSION, RosterPolicyResponse(maximumPokemonCount))

    fun validateSave(incoming: JsonNode, current: JsonNode?) {
        val incomingCount = incoming.path("pokemon").takeIf { it.isArray }?.size() ?: 0
        val hasPendingCapture = !incoming.path("pendingCapturedPokemon").isMissingNode && !incoming.path("pendingCapturedPokemon").isNull
        val currentCount = current?.path("pokemon")?.takeIf { it.isArray }?.size() ?: 0

        if (incomingCount <= maximumPokemonCount) {
            if (hasPendingCapture && incomingCount != maximumPokemonCount) {
                reject("A pending capture requires a full roster")
            }
            return
        }

        // Preserve an existing legacy save only while its owner is reducing it. New over-capacity saves are rejected.
        if (hasPendingCapture || currentCount <= maximumPokemonCount || incomingCount > currentCount) {
            reject("Roster exceeds the server policy maximum of $maximumPokemonCount")
        }
    }

    private fun reject(message: String): Nothing = throw ResponseStatusException(HttpStatusCode.valueOf(422), message)

    companion object {
        const val POLICY_VERSION = 1
    }
}
