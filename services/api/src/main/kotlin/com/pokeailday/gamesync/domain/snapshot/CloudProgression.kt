package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude

@JsonInclude(JsonInclude.Include.NON_NULL)
class CloudProgression(
    var profile: CloudProfile,
    var pendingEvolution: SavePendingEvolution? = null,
    var friendship: Int? = null,
    var queuedLevelUps: List<Int>? = null,
    var suppressesEvolutionForCurrentBatch: Boolean? = null,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(profile, pendingEvolution, friendship, queuedLevelUps, suppressesEvolutionForCurrentBatch)
}
