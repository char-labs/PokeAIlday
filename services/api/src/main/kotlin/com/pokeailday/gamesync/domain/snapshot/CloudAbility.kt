package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude

@JsonInclude(JsonInclude.Include.NON_NULL)
class CloudAbility(
    var slot: Int,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(slot)
}
