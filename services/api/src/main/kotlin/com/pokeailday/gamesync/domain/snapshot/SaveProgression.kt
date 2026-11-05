package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

@JsonInclude(JsonInclude.Include.NON_NULL)
class SaveProgression(
    @set:JsonSetter(nulls = Nulls.FAIL)
    var profile: SaveProfile = SaveProfile(),
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var learnedMoves: MutableList<String> = mutableListOf(),
    @set:JsonSetter(nulls = Nulls.FAIL)
    var processedTokenCount: Long = 0,
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var queuedLevelUps: MutableList<Int> = mutableListOf(),
    @set:JsonSetter(nulls = Nulls.FAIL)
    var suppressesEvolutionForCurrentBatch: Boolean = false,
    var remainingTokens: Long? = null,
    var pendingEvolution: SavePendingEvolution? = null,
) : SnapshotValue() {
    override fun fields(): List<Any?> =
        listOf(
            profile,
            learnedMoves,
            processedTokenCount,
            queuedLevelUps,
            suppressesEvolutionForCurrentBatch,
            remainingTokens,
            pendingEvolution,
        )
}
