package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

@JsonInclude(JsonInclude.Include.NON_NULL)
class SaveEncounter(
    @set:JsonSetter(nulls = Nulls.FAIL)
    var pokemon: SavePokemon = SavePokemon(),
    @set:JsonSetter(nulls = Nulls.FAIL)
    var createdAt: Double = 0.0,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(pokemon, createdAt)
}
