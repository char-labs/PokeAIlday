package com.pokeailday.gamesync.infrastructure.serialization

import com.pokeailday.battle.api.OpponentMovePolicy
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import org.springframework.stereotype.Component
import tools.jackson.databind.ObjectMapper
import java.util.UUID

@Component
class GameSnapshotCodec(
    private val mapper: ObjectMapper,
) {
    fun decode(json: String): GameSaveState = mapper.readValue(json, GameSaveState::class.java).also(::validate)

    fun matchesRequest(
        json: String,
        request: GameCommandRequest,
    ): Boolean = mapper.readValue(json, GameCommandRequest::class.java) == request

    fun serialize(value: Any): String = mapper.writeValueAsString(value)

    fun response(json: String): GameSaveResponse = mapper.readValue(json, GameSaveResponse::class.java)

    fun encode(state: GameSaveState): String = mapper.writeValueAsString(state)

    fun <T : Any> copy(value: T): T = mapper.readValue(mapper.writeValueAsBytes(value), value.javaClass)

    fun validate(state: GameSaveState) {
        require(
            listOfNotNull(state.lastResolvedAt, state.lastFreeRestAt, state.pendingEncounter?.createdAt).all {
                it.isFinite()
            },
        ) { "Invalid save timestamp" }
        require(
            state.inventory.stacks.values
                .all { it >= 0 },
        ) { "Invalid inventory quantity" }
        require(state.money >= 0 && state.encounterXP >= 0 && state.processedTokens >= 0) { "Invalid save counters" }
        require(state.activitySyncVersion in 0..1 && state.activityRemainder in 0L..400000L && state.battleControlGeneration >= 0) {
            "Invalid activity counters"
        }
        state.encounterEpochId?.let(UUID::fromString)
        state.battleControlDeviceId?.let(UUID::fromString)
        require(
            state.pokemon
                .map { it.id.lowercase() }
                .distinct()
                .size == state.pokemon.size,
        ) { "Duplicate Pokémon ID" }
        state.pokemon.forEach(::validatePokemon)
        state.pendingEncounter?.pokemon?.let(::validatePokemon)
        state.battle?.wild?.let(::validatePokemon)
        require(OpponentMovePolicy.supported(state.battle?.opponentPolicy)) { "Unsupported opponent move policy" }
        state.battle?.weather?.let {
            require(it.kind in setOf("sun", "rain", "sandstorm", "hail") && it.remainingTurns in 1..5) { "Invalid battle weather" }
        }
        state.pendingCapturedPokemon?.let(::validatePokemon)
        state.activeID?.let { require(state.pokemon.any { member -> member.id.equals(it, true) }) { "Active Pokémon not owned" } }
    }

    private fun validatePokemon(pokemon: SavePokemon) {
        UUID.fromString(pokemon.id)
        require(
            pokemon.hp >= 0 && pokemon.level() in 1..100 &&
                pokemon.progression.profile.speciesName
                    .isNotBlank(),
        ) { "Invalid Pokémon" }
        require(pokemon.progression.remainingTokens?.let { it in 0L..400000L } != false) { "Invalid progression remainder" }
        require(pokemon.progression.profile.experience in 0L..10000L) { "Invalid progression experience" }
        require(pokemon.progression.queuedLevelUps.size <= 100 && pokemon.progression.queuedLevelUps.all { it in 1..100 }) {
            "Invalid queued levels"
        }
        pokemon.progression.pendingEvolution?.let {
            require(it.level in 1..100 && it.sourceSpeciesName.isNotBlank() && it.targetSpeciesName.isNotBlank()) {
                "Invalid pending evolution"
            }
        }
        pokemon.moves.forEach {
            require(it.name.isNotBlank() && it.pp >= 0 && it.maxPP >= it.pp && it.ppUps in 0..3 && it.power >= 0) { "Invalid move" }
        }
        pokemon.serverStats?.let {
            require(
                it.catalogVersion.isNotBlank() && it.ivs.size == 6 && it.ivs.all { iv -> iv in 0..31 } &&
                    it.values.size == 6 && it.values.all { stat -> stat > 0 } && it.dexNumber in 1..151 && it.captureRate in 1..255,
            ) { "Invalid individual stats" }
        }
    }
}
