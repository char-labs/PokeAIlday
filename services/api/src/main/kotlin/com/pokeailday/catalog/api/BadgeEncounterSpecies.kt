package com.pokeailday.catalog.api

data class BadgeEncounterSpecies(
    val dexNumber: Int,
    val minimumBadges: Int,
    val category: EncounterRarity,
    val weight: Int,
    val minimumLevel: Int = 2,
)
