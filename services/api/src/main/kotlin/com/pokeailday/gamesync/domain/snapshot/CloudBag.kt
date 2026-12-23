package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude

@JsonInclude(JsonInclude.Include.NON_NULL)
class CloudBag(
    var stacks: MutableList<Any>,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(stacks)
}
