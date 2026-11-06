package com.pokeailday.gamesync.application
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.PublishedBattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveAbility
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.web.server.ResponseStatusException
import java.nio.ByteBuffer
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.util.UUID
import java.util.random.RandomGenerator

@Service
class PokemonAbilityService(
    private val catalogs: BattleCatalog,
    private val wild: WildCatalog,
) {
    fun reconcile(state: GameSaveState) {
        val active = catalogs.active()
        if (active.rules.abilities.isEmpty()) return
        val members = state.pokemon + listOfNotNull(state.pendingEncounter?.pokemon, state.battle?.wild, state.pendingCapturedPokemon)
        for (pokemon in members) assign(pokemon, active)
    }

    fun assign(
        pokemon: SavePokemon,
        active: PublishedBattleCatalog = catalogs.active(),
        rng: RandomGenerator? = null,
    ) {
        if (active.rules.abilities.isEmpty()) return
        val dex =
            pokemon.serverStats?.dexNumber
                ?: wild
                    .active()
                    .rules.species
                    .first { it.name == pokemon.progression.profile.speciesName }
                    .dexNumber
        val existing = pokemon.ability
        if (existing != null) {
            val pinned = catalogs.get(existing.catalogVersion).rules
            val slot = pinned.species(existing.dexNumber).abilities.firstOrNull { it.slot == existing.slot }
            val definition = pinned.abilities.firstOrNull { it.id == existing.abilityId }
            if (slot?.abilityId != existing.abilityId || definition == null || definition.identifier != existing.identifier ||
                definition.displayName != existing.displayName || definition.supported != existing.supported
            ) {
                fail()
            }
            if (existing.dexNumber == dex) return
        }
        val slots =
            active.rules
                .species(dex)
                .abilities
                .sortedBy { it.slot }
        val selected =
            if (existing != null) {
                slots.firstOrNull { it.slot == existing.slot } ?: slots.first()
            } else {
                slots[rng?.nextInt(slots.size) ?: stableSlot(pokemon.id, dex, slots.size)]
            }
        val definition = active.rules.abilities.first { it.id == selected.abilityId }
        pokemon.ability =
            SaveAbility(
                active.version,
                dex,
                selected.slot,
                definition.id,
                definition.identifier,
                definition.displayName,
                definition.supported,
            )
    }

    private fun stableSlot(
        id: String,
        dex: Int,
        count: Int,
    ): Int {
        val canonical = UUID.fromString(id).toString()
        val input = "hgss-ability-slot-v1:$canonical:$dex".toByteArray(StandardCharsets.UTF_8)
        val seed = ByteBuffer.wrap(MessageDigest.getInstance("SHA-256").digest(input)).long
        return Math.floorMod(seed, count.toLong()).toInt()
    }

    private fun fail(): Nothing = throw ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, "Invalid stored ability descriptor")
}
