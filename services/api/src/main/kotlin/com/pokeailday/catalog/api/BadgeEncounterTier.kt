package com.pokeailday.catalog.api

data class BadgeEncounterTier(
    val badgeCount: Int,
    val basisPoints: Map<EncounterRarity, Int>,
)
