package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude

@JsonInclude(JsonInclude.Include.NON_NULL)
class CloudBattle(
    var wild: CloudMember? = null,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(wild)
}
