package com.pokeailday.battle.domain

class StaleBattleVersion(
    expected: Long,
    actual: Long,
) : IllegalStateException("Expected battle state version $expected, but was $actual")
