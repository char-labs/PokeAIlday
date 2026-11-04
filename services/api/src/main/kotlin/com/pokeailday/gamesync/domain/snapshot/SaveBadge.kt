package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

@JsonInclude(JsonInclude.Include.NON_NULL)
class SaveBadge(
    @set:JsonSetter(nulls = Nulls.FAIL)
    var badge: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL)
    var earnedAt: Double = 0.0,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(badge, earnedAt)
}
