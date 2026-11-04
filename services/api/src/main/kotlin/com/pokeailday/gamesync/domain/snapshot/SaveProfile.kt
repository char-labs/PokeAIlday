package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

@JsonInclude(JsonInclude.Include.NON_NULL)
class SaveProfile(
    @set:JsonSetter(nulls = Nulls.FAIL)
    var speciesName: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL)
    var level: Int = 0,
    @set:JsonSetter(nulls = Nulls.FAIL)
    var experience: Long = 0,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(speciesName, level, experience)
}
