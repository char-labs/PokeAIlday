package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude

@JsonInclude(JsonInclude.Include.NON_NULL)
class CloudMove(
    var moveId: Int? = null,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(moveId)
}
