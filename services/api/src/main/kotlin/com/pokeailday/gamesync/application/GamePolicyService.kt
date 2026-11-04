package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.api.response.GamePolicyResponse
import com.pokeailday.gamesync.api.response.RosterPolicyResponse
import org.springframework.http.HttpStatusCode
import org.springframework.stereotype.Service
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.JsonNode

@Service
class GamePolicyService(
    private val properties: RosterProperties,
    private val catalog: WildCatalog,
) {
    private val configuredMaximumPokemonCount get() = properties.maximumPokemonCount

    init {
        require(configuredMaximumPokemonCount in 1..6) { "Roster maximum must be between 1 and 6" }
    }

    val maximumPokemonCount: Int get() = minOf(configuredMaximumPokemonCount, catalog.active().rules.maximumPokemonCount)

    fun response() = GamePolicyResponse(POLICY_VERSION, RosterPolicyResponse(maximumPokemonCount))

    fun validateSave(
        incoming: JsonNode,
        current: JsonNode?,
    ) {
        if (current?.path("serverAuthority")?.asBoolean() == true) {
            if (!incoming.path("serverAuthority").asBoolean()) reject("A server-managed save cannot be downgraded")
            for (key in listOf("money", "pendingEncounter", "battle", "pendingCapturedPokemon", "lastResolvedAt")) {
                val before = current.path(key)
                val after = incoming.path(key)
                if (!(before.isMissingNode || before.isNull) || !(after.isMissingNode || after.isNull)) {
                    if (before != after) reject("$key is managed by server commands")
                }
            }

            fun inventory(node: JsonNode): Map<String, Int> {
                val stacks = node.path("inventory").path("stacks")
                return if (stacks.isArray) {
                    stacks
                        .toList()
                        .chunked(2)
                        .filter { it.size == 2 }
                        .associate { it[0].asText() to it[1].asInt() }
                } else {
                    stacks.properties().associate { it.key to it.value.asInt() }
                }
            }
            if (inventory(current) != inventory(incoming)) reject("Inventory is managed by server commands")
            val before = current.path("pokemon").associateBy { it.path("id").asText().lowercase() }
            val after = incoming.path("pokemon").associateBy { it.path("id").asText().lowercase() }
            if (before.keys != after.keys) reject("Roster membership is managed by server commands")
            for ((id, pokemon) in before) {
                if (!pokemon.path("learning").isMissingNode) {
                    val level =
                        after
                            .getValue(id)
                            .path("progression")
                            .path("profile")
                            .path("level")
                            .asInt()
                    if (level !in 1..100 ||
                        level < pokemon.path("learning").path("level").asInt()
                    ) {
                        reject("Progression level cannot regress")
                    }
                    if (pokemon.path("learning") != after.getValue(id).path("learning") ||
                        pokemon.path("moves") != after.getValue(id).path("moves")
                    ) {
                        reject("Learnsets and learned moves are managed by server commands")
                    }
                }
                if (pokemon.path("serverStats") != after.getValue(id).path("serverStats")) reject("Individual stats cannot be overwritten")
                if (pokemon.path("hp") != after.getValue(id).path("hp")) reject("HP is managed by server commands")
                // Progression may append learned moves during the transitional XP flow;
                // existing move PP and power cannot be rewritten through save sync.
                val oldMoves = pokemon.path("moves").toList()
                val newMoves = after.getValue(id).path("moves").toList()
                for (move in oldMoves) {
                    val matching = newMoves.firstOrNull { it.path("name") == move.path("name") } ?: continue
                    for (field in listOf("pp", "maxPP", "power")) {
                        if (matching.path(field) != move.path(field)) reject("Move $field is managed by server commands")
                    }
                }
            }
            if (!current.path("battle").isMissingNode && !current.path("battle").isNull &&
                current.path("activeID") != incoming.path("activeID")
            ) {
                reject("Cannot switch the active Pokémon during battle")
            }
        } else if (incoming.path("serverAuthority").asBoolean() || incoming.path("pokemon").any { !it.path("serverStats").isMissingNode } ||
            incoming.path("pokemon").toList().any { !it.path("learning").isMissingNode && !it.path("learning").isNull } ||
            !incoming
                .path("pendingEncounter")
                .path("pokemon")
                .path("serverStats")
                .isMissingNode ||
            !incoming
                .path("battle")
                .path("wild")
                .path("serverStats")
                .isMissingNode ||
            !incoming.path("pendingCapturedPokemon").path("serverStats").isMissingNode
        ) {
            reject("Server-managed Pokémon require a server command")
        }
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
