package com.pokeailday.catalog.api

data class BadgeEncounterChoice(
    val species: PokemonSpecies,
    val minimumLevel: Int,
    val nextNonLegendaryCount: Int,
    val guaranteedLegendary: Boolean,
    val policyVersion: String?,
)
