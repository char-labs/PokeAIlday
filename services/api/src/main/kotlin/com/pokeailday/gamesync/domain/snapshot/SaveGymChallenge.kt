package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

/** The current opponent is SaveBattle.wild; this queue contains only future opponents. */
class SaveGymChallenge(
    var gymId: String = "",
    var rulesVersion: String = "kanto-gym-v1",
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var remainingOpponents: MutableList<SavePokemon> = mutableListOf(),
    var opponentCount: Int = 0,
    var awaitingSwitch: Boolean = false,
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var playerStatusConditions: MutableMap<String, MutableMap<String, Int>> = mutableMapOf(),
) : SnapshotValue() {
    override fun fields(): List<Any?> =
        listOf(gymId, rulesVersion, remainingOpponents, opponentCount, awaitingSwitch, playerStatusConditions)
}
