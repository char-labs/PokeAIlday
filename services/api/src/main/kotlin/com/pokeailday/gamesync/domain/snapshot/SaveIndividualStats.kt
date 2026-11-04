package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

@JsonInclude(JsonInclude.Include.NON_NULL)
class SaveIndividualStats(
    @set:JsonSetter(nulls = Nulls.FAIL)
    var catalogVersion: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL)
    var dexNumber: Int = 0,
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var ivs: MutableList<Int> = mutableListOf(),
    @set:JsonSetter(nulls = Nulls.FAIL)
    var nature: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var values: MutableList<Int> = mutableListOf(),
    @set:JsonSetter(nulls = Nulls.FAIL)
    var captureRate: Int = 0,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(catalogVersion, dexNumber, ivs, nature, values, captureRate)
}
