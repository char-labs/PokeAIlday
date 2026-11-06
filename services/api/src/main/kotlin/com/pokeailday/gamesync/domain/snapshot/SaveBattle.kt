package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

@JsonInclude(JsonInclude.Include.NON_NULL)
class SaveBattle(
    @set:JsonSetter(nulls = Nulls.FAIL)
    var wild: SavePokemon = SavePokemon(),
    @set:JsonSetter(nulls = Nulls.FAIL)
    var log: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL)
    var captureAttempts: Int = 0,
    var rulesVersion: String? = null,
    @set:JsonSetter(contentNulls = Nulls.FAIL)
    var playerStages: MutableMap<String, Int>? = null,
    @set:JsonSetter(contentNulls = Nulls.FAIL)
    var opponentStages: MutableMap<String, Int>? = null,
    @set:JsonSetter(contentNulls = Nulls.FAIL)
    var playerConditions: MutableMap<String, Int>? = null,
    @set:JsonSetter(contentNulls = Nulls.FAIL)
    var opponentConditions: MutableMap<String, Int>? = null,
    var weather: SaveWeather? = null,
    var opponentPolicy: String? = null,
    var gym: SaveGymChallenge? = null,
) : SnapshotValue() {
    override fun fields(): List<Any?> =
        listOf(
            wild,
            log,
            captureAttempts,
            rulesVersion,
            playerStages,
            opponentStages,
            playerConditions,
            opponentConditions,
            weather,
            opponentPolicy,
            gym,
        )
}
