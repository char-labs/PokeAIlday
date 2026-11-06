package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SavePendingEvolution
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.web.server.ResponseStatusException

/** Server equivalent of PetProgression's level-cost and evolution-decision flow. */
@Service
class ActivityGrowthService(
    private val catalog: WildCatalog,
    private val learning: MoveLearningService,
) {
    fun apply(
        state: GameSaveState,
        credits: Long,
    ) {
        val pokemon = state.activePokemon() ?: return
        val previousMaximum = pokemon.maximumHP()
        val progression = pokemon.progression
        if (credits <= 0 || progression.profile.level >= 100) return
        var tokens = Math.addExact(progression.remainingTokens ?: 0, Math.multiplyExact(credits, 100))
        var experience = progression.profile.experience
        while (experience < 10000) {
            val level = maxOf(5L, experience / 100)
            val cost = 1000 * level * level / 25
            if (tokens < cost) break
            tokens -= cost
            experience += 1
        }
        progression.remainingTokens = if (experience >= 10000) 0 else tokens
        state.activityRemainder = progression.remainingTokens ?: 0
        if (experience == progression.profile.experience) return
        finishGrowth(state, pokemon, previousMaximum, experience)
    }

    fun applyDirectXp(
        state: GameSaveState,
        xp: Int,
    ) {
        require(xp >= 0)
        val pokemon = state.activePokemon() ?: return
        if (xp == 0 || pokemon.level() >= 100) return
        finishGrowth(state, pokemon, pokemon.maximumHP(), minOf(10000L, pokemon.progression.profile.experience + xp))
    }

    private fun finishGrowth(
        state: GameSaveState,
        pokemon: SavePokemon,
        previousMaximum: Int,
        experience: Long,
    ) {
        val progression = pokemon.progression
        progression.profile.experience = experience
        val target = minOf(100, (experience / 100).toInt())
        if (target > progression.profile.level) {
            if (progression.queuedLevelUps.isEmpty() && progression.pendingEvolution == null) {
                progression.suppressesEvolutionForCurrentBatch = false
            }
            val last = progression.queuedLevelUps.lastOrNull() ?: progression.profile.level
            if (target > last) progression.queuedLevelUps.addAll((last + 1)..target)
        }
        advance(pokemon)
        refreshStats(pokemon, previousMaximum)
        learning.reconcile(state)
    }

    fun acceptEvolution(
        state: GameSaveState,
        pokemonId: String? = null,
    ) {
        if (state.battle != null) fail("Cannot evolve during battle")
        val pokemon = member(state, pokemonId)
        val previousMaximum = pokemon.maximumHP()
        val evolution = pokemon.progression.pendingEvolution ?: fail("No pending evolution")
        val species = catalog.active().rules.species
        val source = species.firstOrNull { it.name == pokemon.progression.profile.speciesName } ?: fail("Unknown species")
        val allowed = evolutions[source.dexNumber] ?: fail("No supported level evolution")
        val target = species.first { it.dexNumber == allowed.first }
        if (evolution.sourceSpeciesName != source.name || evolution.targetSpeciesName != target.name ||
            evolution.level != pokemon.level() || evolution.level < allowed.second
        ) {
            fail("Invalid pending evolution")
        }
        pokemon.progression.profile.speciesName = evolution.targetSpeciesName
        pokemon.progression.pendingEvolution = null
        pokemon.serverStats?.let { metadata ->
            val evolvedRules = catalog.get(metadata.catalogVersion).rules
            val evolved = evolvedRules.species.first { it.name == evolution.targetSpeciesName }
            metadata.dexNumber = evolved.dexNumber
            metadata.captureRate = evolved.captureRate
        }
        if (evolution.targetSpeciesName == "Charizard" && evolution.level == 36 && "Wing Attack" !in pokemon.progression.learnedMoves) {
            pokemon.progression.learnedMoves.add("Wing Attack")
        }
        advance(pokemon)
        refreshStats(pokemon, previousMaximum)
        learning.reconcile(state)
    }

    fun cancelEvolution(
        state: GameSaveState,
        pokemonId: String? = null,
    ) {
        if (state.battle != null) fail("Cannot cancel evolution during battle")
        val pokemon = member(state, pokemonId)
        val previousMaximum = pokemon.maximumHP()
        if (pokemon.progression.pendingEvolution == null) fail("No pending evolution")
        pokemon.progression.pendingEvolution = null
        pokemon.progression.suppressesEvolutionForCurrentBatch = true
        advance(pokemon)
        refreshStats(pokemon, previousMaximum)
        learning.reconcile(state)
    }

    private fun member(
        state: GameSaveState,
        id: String?,
    ): SavePokemon = state.pokemon.firstOrNull { it.id.equals(id ?: state.activeID, true) } ?: fail("Pokémon not owned")

    private fun advance(pokemon: SavePokemon) {
        val progression = pokemon.progression
        if (progression.pendingEvolution != null) return
        val species = catalog.active().rules.species
        while (progression.queuedLevelUps.isNotEmpty()) {
            val level = progression.queuedLevelUps.removeAt(0)
            progression.profile.level = level
            progression.profile.experience = maxOf(progression.profile.experience, level * 100L)
            val current = species.first { it.name == progression.profile.speciesName }
            val evolution = evolutions[current.dexNumber]
            if (!progression.suppressesEvolutionForCurrentBatch && evolution != null && level >= evolution.second) {
                val target = species.first { it.dexNumber == evolution.first }
                progression.pendingEvolution = SavePendingEvolution(current.name, target.name, level)
                return
            }
            if (current.name == "Charizard" && level == 36 && "Wing Attack" !in progression.learnedMoves) {
                progression.learnedMoves.add("Wing Attack")
            }
        }
    }

    private fun refreshStats(
        pokemon: SavePokemon,
        previousMaximum: Int,
    ) {
        val metadata = pokemon.serverStats
        if (metadata == null) {
            if (pokemon.hp > 0) pokemon.hp += maxOf(0, pokemon.maximumHP() - previousMaximum)
            return
        }
        val rules = catalog.get(metadata.catalogVersion).rules
        val species = rules.species.first { it.name == pokemon.progression.profile.speciesName }
        val nature = rules.natures.first { it.name == metadata.nature }
        val values = PokemonStats.calculate(species.baseStats, metadata.ivs, pokemon.level(), nature)
        metadata.dexNumber = species.dexNumber
        metadata.captureRate = species.captureRate
        metadata.values = values.toMutableList()
        pokemon.hp = if (pokemon.hp == 0) 0 else (pokemon.hp + values[0] - previousMaximum).coerceIn(1, values[0])
    }

    private fun fail(message: String): Nothing = throw ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, message)

    private companion object {
        // Same Kanto-only level evolutions as the local PetProgression baseline.
        val evolutions =
            mapOf(
                1 to (2 to 16),
                2 to (3 to 32),
                4 to (5 to 16),
                5 to (6 to 36),
                7 to (8 to 16),
                8 to (9 to 36),
                10 to (11 to 7),
                11 to (12 to 10),
                13 to (14 to 7),
                14 to (15 to 10),
                16 to (17 to 18),
                17 to (18 to 36),
                19 to (20 to 20),
                21 to (22 to 20),
                23 to (24 to 22),
                27 to (28 to 22),
                29 to (30 to 16),
                32 to (33 to 16),
                41 to (42 to 22),
                43 to (44 to 21),
                46 to (47 to 24),
                48 to (49 to 31),
                50 to (51 to 26),
                52 to (53 to 28),
                54 to (55 to 33),
                56 to (57 to 28),
                60 to (61 to 25),
                63 to (64 to 16),
                66 to (67 to 28),
                69 to (70 to 21),
                72 to (73 to 30),
                74 to (75 to 25),
                77 to (78 to 40),
                79 to (80 to 37),
                81 to (82 to 30),
                84 to (85 to 31),
                86 to (87 to 34),
                88 to (89 to 38),
                92 to (93 to 25),
                96 to (97 to 26),
                98 to (99 to 28),
                100 to (101 to 30),
                104 to (105 to 28),
                109 to (110 to 35),
                111 to (112 to 42),
                116 to (117 to 32),
                118 to (119 to 33),
                129 to (130 to 20),
                138 to (139 to 40),
                140 to (141 to 40),
                147 to (148 to 30),
                148 to (149 to 55),
            )
    }
}
