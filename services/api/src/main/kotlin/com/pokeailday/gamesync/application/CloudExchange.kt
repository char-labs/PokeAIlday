package com.pokeailday.gamesync.application

import com.pokeailday.gamesync.domain.snapshot.CloudMember
import com.pokeailday.gamesync.domain.snapshot.CloudState
import com.pokeailday.gamesync.domain.snapshot.SavePendingEvolution
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Component
import org.springframework.web.server.ResponseStatusException
import java.util.UUID

@Component
class CloudExchange(
    private val codec: GameSnapshotCodec,
) {
    fun pet(
        state: CloudState,
        id: UUID,
    ): CloudMember {
        if (state.battle != null || state.nicknameOfferID != null || state.pendingCapturedPokemon != null) conflict()
        if (state.pokemon.any { it.progression.pendingEvolution != null }) conflict()
        val pet = state.pokemon.firstOrNull { it.id.equals(id.toString(), true) } ?: conflict()
        val stats = pet.serverStats ?: conflict()
        if (stats.dexNumber !in 1..251 || stats.ivs.size != 6 || stats.ivs.any { it !in 0..31 } ||
            stats.nature.isBlank() || pet.moves.size !in 1..4 ||
            pet.moves.any { (it.moveId ?: 0) !in 1..467 } || pet.hp !in 0..999
        ) {
            conflict()
        }
        if (pet.heldItem != null && pet.heldItem !in heldItems) conflict()
        return pet
    }

    fun replace(
        original: CloudState,
        outgoing: CloudMember,
        incoming: CloudMember,
    ): CloudState {
        val state = codec.copy(original)
        val party = state.pokemon
        val index = party.indexOfFirst { it.id == outgoing.id }
        if (index < 0) conflict()
        val arrived = codec.copy(incoming)
        if (outgoing.heldItem == "exp-share") returnShare(state)
        if (arrived.heldItem == "exp-share") arrived.heldItem = null
        val dex = arrived.serverStats?.dexNumber ?: conflict()
        val progress = arrived.progression
        val profile = progress.profile
        progress.friendship = friendship(dex)
        progress.queuedLevelUps = emptyList()
        progress.suppressesEvolutionForCurrentBatch = false
        // The app consumes the held item only when the player accepts the evolution.
        progress.pendingEvolution =
            target(dex, arrived.heldItem.orEmpty())?.let { name ->
                SavePendingEvolution(profile.speciesName, name, profile.level)
            }
        party[index] = arrived
        state.activeID = party.firstOrNull { it.hp > 0 }?.id ?: conflict()
        val caught = state.caughtSpecies ?: mutableListOf<Int>().also { state.caughtSpecies = it }
        if (dex !in caught) caught.add(dex)
        if (dex == 201) {
            val form = arrived.unownForm ?: "a"
            val forms = state.unownForms ?: mutableListOf<String>().also { state.unownForms = it }
            if (form !in forms) forms.add(form)
        }
        return state
    }

    private fun returnShare(state: CloudState) {
        val bag = state.inventory ?: conflict()
        if ("expShare" in bag.stacks || bag.stacks.size % 2 != 0) conflict()
        bag.stacks.add("expShare")
        bag.stacks.add(1)
    }

    private fun friendship(dex: Int): Int =
        when (dex) {
            35, 36, 113, 173, 242 -> 140
            150, 249, 250 -> 0
            151, 251 -> 100
            144, 145, 146, 147, 148, 149, 197, 198, 200, 215, 228, 229, 243, 244, 245, 246, 247, 248 -> 35
            else -> 70
        }

    private fun target(
        dex: Int,
        held: String,
    ): String? =
        when (dex) {
            64 -> "Alakazam"
            67 -> "Machamp"
            75 -> "Golem"
            93 -> "Gengar"
            61 -> "Politoed".takeIf { held == "kings-rock" }
            79 -> "Slowking".takeIf { held == "kings-rock" }
            95 -> "Steelix".takeIf { held == "metal-coat" }
            123 -> "Scizor".takeIf { held == "metal-coat" }
            117 -> "Kingdra".takeIf { held == "dragon-scale" }
            137 -> "Porygon2".takeIf { held == "up-grade" }
            else -> null
        }

    private val heldItems =
        setOf(
            "exp-share",
            "focus-sash",
            "focus-band",
            "choice-band",
            "choice-scarf",
            "scope-lens",
            "muscle-band",
            "bright-powder",
            "white-herb",
            "power-herb",
            "toxic-orb",
            "flame-orb",
            "leftovers",
            "life-orb",
            "choice-specs",
            "expert-belt",
            "quick-claw",
            "shell-bell",
            "wise-glasses",
            "mental-herb",
            "kings-rock",
            "metal-coat",
            "dragon-scale",
            "up-grade",
            "cheri-berry",
            "chesto-berry",
            "pecha-berry",
            "rawst-berry",
            "aspear-berry",
            "leppa-berry",
            "oran-berry",
            "lum-berry",
            "sitrus-berry",
        )

    private fun conflict(): Nothing = throw ResponseStatusException(HttpStatus.CONFLICT, "TRADE_UNAVAILABLE")
}
