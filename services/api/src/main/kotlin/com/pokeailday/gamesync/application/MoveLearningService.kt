package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.MoveDefinition
import com.pokeailday.catalog.api.PublishedBattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.JsonNode
import tools.jackson.databind.ObjectMapper
import tools.jackson.databind.node.ObjectNode

@Service
class MoveLearningService(
    private val catalogs: BattleCatalog,
    private val wild: WildCatalog,
    private val mapper: ObjectMapper,
) {
    private fun tree(value: Any): JsonNode = mapper.readTree(mapper.writeValueAsString(value))

    fun dex(pokemon: JsonNode): Int =
        pokemon
            .path("serverStats")
            .path("dexNumber")
            .takeIf { it.isNumber }
            ?.asInt()
            ?: wild
                .active()
                .rules.species
                .first {
                    it.name ==
                        pokemon
                            .path(
                                "progression",
                            ).path("profile")
                            .path("speciesName")
                            .asText()
                }.dexNumber

    fun moveNode(
        move: MoveDefinition,
        previous: JsonNode? = null,
    ): JsonNode {
        val ups = previous?.path("ppUps")?.asInt()?.coerceIn(0, 3) ?: 0
        val maximum = move.pp + move.pp / 5 * ups
        return tree(
            mapOf(
                "moveId" to move.id,
                "name" to move.name,
                "displayName" to move.displayName,
                "power" to move.power,
                "pp" to (previous?.path("pp")?.asInt()?.coerceIn(0, maximum) ?: maximum),
                "maxPP" to maximum,
                "basePP" to move.pp,
                "ppUps" to ups,
                "type" to move.type,
                "damageClass" to move.damageClass,
                "supported" to move.supported,
            ),
        )
    }

    fun adopt(
        pokemon: ObjectNode,
        catalog: PublishedBattleCatalog = catalogs.active(),
    ) {
        val level =
            pokemon
                .path("progression")
                .path("profile")
                .path("level")
                .asInt()
        val entries =
            catalog.rules
                .species(dex(pokemon))
                .learnset
                .filter { it.level <= level }
        val ids = entries.map { it.moveId }.distinct()
        val existing = pokemon.path("moves").toList()
        pokemon.set(
            "moves",
            tree(
                ids.takeLast(catalog.rules.maximumMoves).map { id ->
                    val move = catalog.rules.move(id)
                    moveNode(move, existing.firstOrNull { it.path("moveId").asInt() == id || it.path("name").asText() == move.name })
                },
            ),
        )
        pokemon.set(
            "learning",
            tree(
                mapOf(
                    "catalogVersion" to catalog.version,
                    "level" to level,
                    "species" to dex(pokemon),
                    "processed" to ids,
                    "pending" to emptyList<JsonNode>(),
                ),
            ),
        )
    }

    /** Called at a server-command boundary after accepted XP/progression sync. */
    fun reconcile(state: ObjectNode) {
        if (!state.path("battle").isMissingNode && !state.path("battle").isNull) return
        for (member in state.path("pokemon")) {
            val pokemon = member as ObjectNode
            val learning = pokemon.path("learning") as? ObjectNode
            if (learning == null) {
                adopt(pokemon)
                continue
            }
            val catalog = catalogs.get(learning.path("catalogVersion").asText())
            val level =
                pokemon
                    .path("progression")
                    .path("profile")
                    .path("level")
                    .asInt()
            val oldLevel = learning.path("level").asInt()
            if (level < oldLevel) throw ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY, "Learning level cannot regress")
            val species = dex(pokemon)
            val processed =
                learning
                    .path("processed")
                    .toList()
                    .map { it.asInt() }
                    .toMutableSet()
            val pending = learning.path("pending").toList().toMutableList()
            val known = pokemon.path("moves").toList().toMutableList()
            for (entry in catalog.rules.species(species).learnset) {
                val eligible = entry.level in (oldLevel + 1)..level || (species != learning.path("species").asInt() && entry.level == level)
                if (!eligible || entry.moveId in processed || pending.any { it.path("moveId").asInt() == entry.moveId }) continue
                if (known.any { it.path("moveId").asInt() == entry.moveId }) {
                    processed.add(entry.moveId)
                    continue
                }
                val node = moveNode(catalog.rules.move(entry.moveId))
                if (known.size < catalog.rules.maximumMoves && pending.isEmpty()) {
                    known.add(node)
                    processed.add(entry.moveId)
                } else {
                    pending.add(node)
                }
            }
            pokemon.set("moves", tree(known))
            learning.put("level", level)
            learning.put("species", species)
            learning.set("processed", tree(processed.toList()))
            learning.set("pending", tree(pending))
        }
    }

    fun choose(
        state: ObjectNode,
        pokemonID: String,
        moveID: Int,
        slot: Int,
    ) {
        if (!state.path("battle").isMissingNode && !state.path("battle").isNull) {
            throw ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY, "Cannot learn during battle")
        }
        val pokemon =
            state.path("pokemon").firstOrNull { it.path("id").asText().equals(pokemonID, true) } as? ObjectNode
                ?: throw ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY, "Pokémon not owned")
        val learning = pokemon.path("learning") as? ObjectNode ?: error("Reconcile before choosing")
        val pending = learning.path("pending").toList().toMutableList()
        if (pending.firstOrNull()?.path("moveId")?.asInt() != moveID) {
            throw ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY, "Choose the first pending move")
        }
        val known = pokemon.path("moves").toList().toMutableList()
        if (slot != -1) {
            if (slot !in known.indices) throw ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY, "Choose an existing move to forget")
            known[slot] = pending.first()
        }
        pending.removeAt(0)
        val processed =
            learning
                .path("processed")
                .toList()
                .map { it.asInt() }
                .toMutableSet()
                .also { it.add(moveID) }
        pokemon.set("moves", tree(known))
        learning.set("pending", tree(pending))
        learning.set("processed", tree(processed.toList()))
    }
}
