package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.MoveDefinition
import com.pokeailday.catalog.api.PublishedBattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveLearning
import com.pokeailday.gamesync.domain.snapshot.SaveMove
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.web.server.ResponseStatusException
import java.util.random.RandomGenerator

@Service
class MoveLearningService(
    private val catalogs: BattleCatalog,
    private val wild: WildCatalog,
    private val abilities: PokemonAbilityService = PokemonAbilityService(catalogs, wild),
) {
    fun dex(pokemon: SavePokemon): Int =
        pokemon.serverStats?.dexNumber ?: wild
            .active()
            .rules.species
            .first {
                it.name == pokemon.progression.profile.speciesName
            }.dexNumber

    fun learnedMove(
        move: MoveDefinition,
        previous: SaveMove? = null,
    ): SaveMove {
        val ups = previous?.ppUps?.coerceIn(0, 3) ?: 0
        val maximum = move.pp + move.pp / 5 * ups
        return SaveMove(
            name = move.name,
            power = move.power,
            pp = previous?.pp?.coerceIn(0, maximum) ?: maximum,
            maxPP = maximum,
            basePP = move.pp,
            ppUps = ups,
            moveId = move.id,
            displayName = move.displayName,
            type = move.type,
            damageClass = move.damageClass,
            supported = move.supported,
        ).also { result ->
            previous?.extraProperties()?.forEach { (key, value) -> result.preserveProperty(key, value) }
        }
    }

    fun adopt(
        pokemon: SavePokemon,
        catalog: PublishedBattleCatalog = catalogs.active(),
        abilityRandom: RandomGenerator? = null,
    ) {
        abilities.assign(pokemon, catalog, abilityRandom)
        val level = pokemon.level()
        val ids =
            catalog.rules
                .species(dex(pokemon))
                .learnset
                .filter { it.level <= level }
                .map { it.moveId }
                .distinct()
        val existing = pokemon.moves
        pokemon.moves =
            ids
                .takeLast(catalog.rules.maximumMoves)
                .map { id ->
                    val move = catalog.rules.move(id)
                    learnedMove(move, existing.firstOrNull { it.moveId == id || it.name == move.name })
                }.toMutableList()
        pokemon.learning = SaveLearning(catalog.version, level, dex(pokemon), ids.toMutableList())
    }

    fun reconcile(state: GameSaveState) {
        abilities.reconcile(state)
        if (state.battle != null) return
        val active = catalogs.active()
        for (pokemon in state.pokemon) {
            val checkpoint = pokemon.learning
            if (checkpoint == null) {
                adopt(pokemon)
                continue
            }
            // v2 enables weather; v3 adds ability/flag metadata; v4 only renames moves to their HGSS Korean names.
            // None changes IDs, PP, power or learnsets. Upgrade outside a battle so pinned battles retain their rules.
            if (checkpoint.catalogVersion in setOf("hgss-battle-v1", "hgss-battle-v2", "hgss-battle-v3") &&
                active.version in setOf("hgss-battle-v2", "hgss-battle-v3", "hgss-battle-v4") &&
                checkpoint.catalogVersion != active.version
            ) {
                for (move in pokemon.moves + checkpoint.pending) {
                    move.moveId?.let { move.displayName = active.rules.move(it).displayName }
                    if (move.moveId in setOf(201, 240, 241, 258)) {
                        move.supported = active.rules.move(requireNotNull(move.moveId)).supported
                    }
                }
                checkpoint.catalogVersion = active.version
            }
            val catalog = catalogs.get(checkpoint.catalogVersion)
            val level = pokemon.level()
            if (level < checkpoint.level) fail("Learning level cannot regress")
            val species = dex(pokemon)
            val processed = checkpoint.processed.toMutableSet()
            for (entry in catalog.rules.species(species).learnset) {
                val eligible = entry.level in (checkpoint.level + 1)..level || (species != checkpoint.species && entry.level == level)
                if (!eligible || entry.moveId in processed || checkpoint.pending.any { it.moveId == entry.moveId }) continue
                if (pokemon.moves.any { it.moveId == entry.moveId }) {
                    processed.add(entry.moveId)
                    continue
                }
                val move = learnedMove(catalog.rules.move(entry.moveId))
                if (pokemon.moves.size < catalog.rules.maximumMoves && checkpoint.pending.isEmpty()) {
                    pokemon.moves.add(move)
                    processed.add(entry.moveId)
                } else {
                    checkpoint.pending.add(move)
                }
            }
            checkpoint.level = level
            checkpoint.species = species
            checkpoint.processed = processed.toMutableList()
        }
    }

    fun choose(
        state: GameSaveState,
        pokemonID: String,
        moveID: Int,
        slot: Int,
    ) {
        if (state.battle != null) fail("Cannot learn during battle")
        val pokemon = state.pokemon.firstOrNull { it.id.equals(pokemonID, true) } ?: fail("Pokémon not owned")
        val checkpoint = pokemon.learning ?: error("Reconcile before choosing")
        if (checkpoint.pending.firstOrNull()?.moveId != moveID) fail("Choose the first pending move")
        if (slot != -1) {
            if (slot !in pokemon.moves.indices) fail("Choose an existing move to forget")
            pokemon.moves[slot] = checkpoint.pending.first()
        }
        checkpoint.pending.removeAt(0)
        if (moveID !in checkpoint.processed) checkpoint.processed.add(moveID)
    }

    private fun fail(message: String): Nothing = throw ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, message)
}
