package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude

@JsonInclude(JsonInclude.Include.NON_NULL)
class CloudMember(
    var id: String,
    var hp: Int,
    var progression: CloudProgression,
    var moves: List<CloudMove>,
    var serverStats: CloudStats? = null,
    var ability: CloudAbility? = null,
    var heldItem: String? = null,
    var effortValues: List<Int>? = null,
    var unownForm: String? = null,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(id, hp, progression, moves, serverStats, ability, heldItem, effortValues, unownForm)
}
