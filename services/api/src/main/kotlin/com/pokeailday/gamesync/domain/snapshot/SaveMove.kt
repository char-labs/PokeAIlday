package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

@JsonInclude(JsonInclude.Include.NON_NULL)
class SaveMove(
    @set:JsonSetter(nulls = Nulls.FAIL)
    var name: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL)
    var power: Int = 0,
    @set:JsonSetter(nulls = Nulls.FAIL)
    var pp: Int = 0,
    @set:JsonSetter(nulls = Nulls.FAIL)
    var maxPP: Int = 0,
    var basePP: Int? = null,
    @set:JsonSetter(nulls = Nulls.FAIL)
    var ppUps: Int = 0,
    var moveId: Int? = null,
    var displayName: String? = null,
    var type: String? = null,
    var damageClass: String? = null,
    var supported: Boolean? = null,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(name, power, pp, maxPP, basePP, ppUps, moveId, displayName, type, damageClass, supported)
}
