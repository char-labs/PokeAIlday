package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude

@JsonInclude(JsonInclude.Include.NON_NULL)
class CloudProfile(
    var speciesName: String,
    var level: Int,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(speciesName, level)
}
