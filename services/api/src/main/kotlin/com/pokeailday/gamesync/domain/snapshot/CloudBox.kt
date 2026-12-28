package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude

@JsonInclude(JsonInclude.Include.NON_NULL)
class CloudBox(
    var slots: List<CloudMember?>,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(slots)
}
