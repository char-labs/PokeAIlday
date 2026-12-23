package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.PublishedBattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.domain.snapshot.CloudMember
import com.pokeailday.gamesync.domain.snapshot.SaveAbility
import com.pokeailday.gamesync.domain.snapshot.SaveIndividualStats
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.infrastructure.CloudSaveRepository
import com.pokeailday.gamesync.infrastructure.CloudTradeRepository
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Component
import org.springframework.web.server.ResponseStatusException
import java.util.UUID

@Component
class CloudRoster(
    private val saves: CloudSaveRepository,
    private val owners: CloudTradeRepository,
    private val wild: WildCatalog,
    private val learning: MoveLearningService,
) {
    fun connected(owner: UUID) = saves.latest(owner) != null

    fun lead(
        owner: UUID,
        catalog: PublishedBattleCatalog,
    ): SavePokemon {
        val state = saves.latest(owner)?.state ?: invalid()
        if (state.battle != null || state.pendingCapturedPokemon != null) invalid()
        val member = state.pokemon.firstOrNull { it.id == state.activeID } ?: invalid()
        val fighter = copyForBattle(member, catalog)
        owners.register(owner, UUID.fromString(fighter.id))
        return fighter
    }

    // Reconstruct a fresh combatant. In particular, never trust damage, max PP, client stats or an ability descriptor.
    fun copyForBattle(
        member: CloudMember,
        catalog: PublishedBattleCatalog,
    ): SavePokemon {
        val source = wild.active()
        val stats = member.serverStats ?: invalid()
        val profile = member.progression.profile
        val level = profile.level
        val dex = stats.dexNumber
        val species = catalog.rules.cloudSpecies.firstOrNull { it.dexNumber == dex && it.name == profile.speciesName } ?: invalid()
        val definition = catalog.rules.species.firstOrNull { it.dexNumber == dex } ?: invalid()
        val nature = source.rules.natures.firstOrNull { it.name == stats.nature } ?: invalid()
        val ivs = stats.ivs
        val effort = member.effortValues ?: List(6) { 0 }
        if (ivs.size != 6 || ivs.any { it !in 0..31 } || effort.size != 6 || effort.any { it !in 0..255 } ||
            effort.sum() > 510 || member.hp !in 1..999 || level !in 1..100
        ) {
            invalid()
        }
        val values = PokemonStats.calculate(species.baseStats, ivs, level, nature, effort)
        val moves =
            member.moves.map { move ->
                val id = move.moveId ?: invalid()
                if (definition.learnset.none { it.level <= level && it.moveId == id }) invalid()
                val learned = learning.learnedMove(catalog.rules.moves.firstOrNull { it.id == id } ?: invalid())
                // Disabled slots stay visible at their original positions. Zero PP lets both clients and
                // the server reach Struggle when all usable moves have been exhausted.
                if (learned.supported != true) learned.pp = 0
                learned
            }
        if (moves.size !in 1..4 || moves.distinctBy { it.moveId }.size != moves.size || moves.none { it.pp > 0 }) invalid()
        val slot = definition.abilities.firstOrNull { it.slot == member.ability?.slot } ?: invalid()
        val ability = catalog.rules.abilities.firstOrNull { it.id == slot.abilityId && it.supported } ?: invalid()
        return SavePokemon(
            id = member.id,
            hp = values.first(),
            progression = SaveProgression(profile = SaveProfile(species.name, level)),
            moves = moves.toMutableList(),
            serverStats =
                SaveIndividualStats(
                    catalog.version,
                    dex,
                    ivs.toMutableList(),
                    nature.name,
                    values.toMutableList(),
                    species.captureRate,
                ),
            ability = SaveAbility(catalog.version, dex, slot.slot, ability.id, ability.identifier, ability.displayName, true),
        )
    }

    private fun invalid(): Nothing = throw ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, "CLOUD_MEMBER_UNSUPPORTED")
}
