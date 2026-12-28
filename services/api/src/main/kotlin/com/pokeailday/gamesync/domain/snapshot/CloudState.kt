package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude

@JsonInclude(JsonInclude.Include.NON_NULL)
class CloudState(
    var pokemon: MutableList<CloudMember>,
    var money: Int,
    var encounterXP: Int,
    var activeID: String? = null,
    var pendingCapturedPokemon: CloudMember? = null,
    var storage: CloudStorage? = null,
    var inventory: CloudBag? = null,
    var caughtSpecies: MutableList<Int>? = null,
    var unownForms: MutableList<String>? = null,
    var nicknameOfferID: String? = null,
    var battle: CloudBattle? = null,
) : SnapshotValue() {
    override fun fields(): List<Any?> =
        listOf(
            pokemon,
            money,
            encounterXP,
            activeID,
            pendingCapturedPokemon,
            storage,
            inventory,
            caughtSpecies,
            unownForms,
            nicknameOfferID,
            battle,
        )
}
