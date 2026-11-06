package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

/** Server-owned proof of sequential gym victories. Legacy display badges are not proof. */
class SaveGymProgress(
    var rulesVersion: String = "kanto-gym-v1",
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var clearedBadges: MutableList<String> = mutableListOf(),
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(rulesVersion, clearedBadges)
}
