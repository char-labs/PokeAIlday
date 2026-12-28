package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude

@JsonInclude(JsonInclude.Include.NON_NULL)
class CloudStats(
    var dexNumber: Int,
    var ivs: List<Int>,
    var nature: String,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(dexNumber, ivs, nature)
}
