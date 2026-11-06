package com.pokeailday.gamesync.domain.snapshot
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

class SaveAbility(
    @set:JsonSetter(nulls = Nulls.FAIL) var catalogVersion: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL) var dexNumber: Int = 0,
    @set:JsonSetter(nulls = Nulls.FAIL) var slot: Int = 0,
    @set:JsonSetter(nulls = Nulls.FAIL) var abilityId: Int = 0,
    @set:JsonSetter(nulls = Nulls.FAIL) var identifier: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL) var displayName: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL) var supported: Boolean = false,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(catalogVersion, dexNumber, slot, abilityId, identifier, displayName, supported)
}
