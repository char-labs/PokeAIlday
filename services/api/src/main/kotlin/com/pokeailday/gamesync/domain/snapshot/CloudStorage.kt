package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude

@JsonInclude(JsonInclude.Include.NON_NULL)
class CloudStorage(
    var boxes: List<CloudBox>,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(boxes)
}
