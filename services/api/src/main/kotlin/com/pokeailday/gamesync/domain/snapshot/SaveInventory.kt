package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

@JsonInclude(JsonInclude.Include.NON_NULL)
class SaveInventory(
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var stacks: MutableMap<String, Int> = linkedMapOf(),
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(stacks)
}
