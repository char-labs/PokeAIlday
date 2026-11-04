package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

@JsonInclude(JsonInclude.Include.NON_NULL)
class SaveLearning(
    @set:JsonSetter(nulls = Nulls.FAIL)
    var catalogVersion: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL)
    var level: Int = 0,
    @set:JsonSetter(nulls = Nulls.FAIL)
    var species: Int = 0,
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var processed: MutableList<Int> = mutableListOf(),
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var pending: MutableList<SaveMove> = mutableListOf(),
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(catalogVersion, level, species, processed, pending)
}
