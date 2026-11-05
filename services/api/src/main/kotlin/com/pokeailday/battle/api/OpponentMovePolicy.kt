package com.pokeailday.battle.api

object OpponentMovePolicy {
    const val LEGACY_RANDOM = "legacy-random-v1"
    const val EXPECTED_DAMAGE = "expected-damage-v1"

    fun supported(value: String?): Boolean = value == null || value in setOf(LEGACY_RANDOM, EXPECTED_DAMAGE)
}
