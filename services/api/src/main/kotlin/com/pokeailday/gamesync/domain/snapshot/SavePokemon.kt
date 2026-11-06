package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

@JsonInclude(JsonInclude.Include.NON_NULL)
class SavePokemon(
    @set:JsonSetter(nulls = Nulls.FAIL)
    var id: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL)
    var hp: Int = -1,
    @set:JsonSetter(nulls = Nulls.FAIL)
    var progression: SaveProgression = SaveProgression(),
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var moves: MutableList<SaveMove> = mutableListOf(),
    var status: String? = null,
    var serverStats: SaveIndividualStats? = null,
    var learning: SaveLearning? = null,
    var ability: SaveAbility? = null,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(id, hp, progression, moves, status, serverStats, learning, ability)

    fun level(): Int = progression.profile.level

    fun maximumHP(): Int = serverStats?.values?.firstOrNull() ?: (20 + level() * 2)
}
