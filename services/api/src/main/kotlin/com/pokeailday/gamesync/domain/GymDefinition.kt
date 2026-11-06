package com.pokeailday.gamesync.domain

data class GymDefinition(
    val id: String,
    val city: String,
    val leader: String,
    val team: List<GymPokemonDefinition>,
)
