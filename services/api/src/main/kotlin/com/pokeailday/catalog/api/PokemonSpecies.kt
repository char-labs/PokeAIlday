package com.pokeailday.catalog.api

data class PokemonSpecies(
    val dexNumber: Int,
    val name: String,
    val baseStats: List<Int>,
    val captureRate: Int,
    val encounterWeight: Int,
)
