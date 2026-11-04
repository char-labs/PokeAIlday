package com.pokeailday.gamesync.application

data class PartyIndividual(
    val level: Int,
    val ivs: List<Int>?,
) {
    init {
        require(level in 1..100)
        require(ivs == null || (ivs.size == 6 && ivs.all { it in 0..31 }))
    }
}
