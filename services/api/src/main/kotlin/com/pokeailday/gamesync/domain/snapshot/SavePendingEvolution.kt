package com.pokeailday.gamesync.domain.snapshot

data class SavePendingEvolution(
    val sourceSpeciesName: String,
    val targetSpeciesName: String,
    val level: Int,
)
