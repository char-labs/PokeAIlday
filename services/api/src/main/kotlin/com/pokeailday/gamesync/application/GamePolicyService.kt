package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.api.response.GamePolicyResponse
import com.pokeailday.gamesync.api.response.RosterPolicyResponse
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import org.springframework.http.HttpStatusCode
import org.springframework.stereotype.Service
import org.springframework.web.server.ResponseStatusException

@Service
class GamePolicyService(
    private val properties: RosterProperties,
    private val catalog: WildCatalog,
) {
    init {
        require(properties.maximumPokemonCount in 1..6) { "Roster maximum must be between 1 and 6" }
    }

    val maximumPokemonCount: Int get() = minOf(properties.maximumPokemonCount, catalog.active().rules.maximumPokemonCount)

    fun response() = GamePolicyResponse(POLICY_VERSION, RosterPolicyResponse(maximumPokemonCount))

    fun normalizeEncounterProgress(
        state: GameSaveState,
        previous: GameSaveState? = null,
    ) {
        fun blocked(save: GameSaveState): Boolean =
            save.pendingEncounter != null || save.battle != null || save.pendingCapturedPokemon != null

        if (blocked(state) || previous?.let(::blocked) == true) state.encounterProgressRemainder = 0
        state.encounterXP =
            if (blocked(state) || previous?.let(::blocked) == true) {
                0
            } else {
                state.encounterXP.coerceIn(0, catalog.active().rules.encounterXP)
            }
    }

    fun validateSave(
        incoming: GameSaveState,
        current: GameSaveState?,
    ) {
        if (incoming.gymProgress != current?.gymProgress || incoming.caughtSpecies != current?.caughtSpecies.orEmpty() ||
            incoming.legendaryEncounterCount != (current?.legendaryEncounterCount ?: 0)
        ) {
            reject("Gym progress and encounter history are managed by server commands")
        }
        if (incoming.battle?.gym != current?.battle?.gym) reject("Gym battles are managed by server commands")
        if (current?.serverAuthority == true && current.earnedGymBadges != incoming.earnedGymBadges) {
            reject("Gym badges are managed by server commands")
        }
        if (incoming.encounterProgressRemainder != (current?.encounterProgressRemainder ?: 0) ||
            incoming.encounterProgressVersion != current?.encounterProgressVersion
        ) {
            reject("Encounter progress is managed by server")
        }
        val oldMembers = current?.pokemon?.associateBy { it.id.lowercase() }.orEmpty()
        for (pokemon in incoming.pokemon) {
            if (pokemon.ability != oldMembers[pokemon.id.lowercase()]?.ability) reject("Abilities are managed by server commands")
        }
        if (current?.serverAuthority == true) {
            if (!incoming.serverAuthority) reject("A server-managed save cannot be downgraded")
            if (current.money != incoming.money || current.pendingEncounter != incoming.pendingEncounter ||
                current.battle != incoming.battle || current.pendingCapturedPokemon != incoming.pendingCapturedPokemon ||
                current.lastResolvedAt != incoming.lastResolvedAt
            ) {
                reject("Encounter and currency are managed by server commands")
            }
            if (current.inventory != incoming.inventory) reject("Inventory is managed by server commands")
            val before = current.pokemon.associateBy { it.id.lowercase() }
            val after = incoming.pokemon.associateBy { it.id.lowercase() }
            if (before.keys != after.keys || after.size != incoming.pokemon.size) reject("Roster membership is managed by server commands")
            for ((id, pokemon) in before) {
                val updated = after.getValue(id)
                pokemon.learning?.let { checkpoint ->
                    if (updated.level() !in 1..100 || updated.level() < checkpoint.level) reject("Progression level cannot regress")
                    if (checkpoint != updated.learning ||
                        pokemon.moves != updated.moves
                    ) {
                        reject("Learnsets and learned moves are managed by server commands")
                    }
                }
                if (pokemon.serverStats != updated.serverStats) reject("Individual stats cannot be overwritten")
                if (pokemon.hp != updated.hp) reject("HP is managed by server commands")
                for (move in pokemon.moves) {
                    val matching = updated.moves.firstOrNull { it.name == move.name } ?: continue
                    if (move.pp != matching.pp || move.maxPP != matching.maxPP ||
                        move.power != matching.power
                    ) {
                        reject("Move PP and power are managed by server commands")
                    }
                }
            }
            if (current.battle != null && current.activeID != incoming.activeID) reject("Cannot switch the active Pokémon during battle")
        } else if (incoming.serverAuthority || incoming.pokemon.any { it.serverStats != null || it.learning != null } ||
            incoming.pendingEncounter?.pokemon?.serverStats != null || incoming.battle?.wild?.serverStats != null ||
            incoming.pendingCapturedPokemon?.serverStats != null
        ) {
            reject("Server-managed Pokémon require a server command")
        }

        val count = incoming.pokemon.size
        val previousCount = current?.pokemon?.size ?: 0
        if (count <= maximumPokemonCount) {
            if (incoming.pendingCapturedPokemon != null && count != maximumPokemonCount) reject("A pending capture requires a full roster")
        } else if (incoming.pendingCapturedPokemon != null || previousCount <= maximumPokemonCount || count > previousCount) {
            reject("Roster exceeds the server policy maximum of $maximumPokemonCount")
        }
    }

    private fun reject(message: String): Nothing = throw ResponseStatusException(HttpStatusCode.valueOf(422), message)

    companion object {
        const val POLICY_VERSION = 1
    }
}
