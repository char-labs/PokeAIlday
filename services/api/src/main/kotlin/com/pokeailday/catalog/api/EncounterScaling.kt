package com.pokeailday.catalog.api

data class EncounterScaling(
    val levelOffsetMinimum: Int,
    val levelOffsetMaximum: Int,
    val ivOffsetMinimum: Int,
    val ivOffsetMaximum: Int,
    val minimumLevel: Int,
    val maximumLevel: Int,
) {
    init {
        require(levelOffsetMinimum in -99..99 && levelOffsetMaximum in levelOffsetMinimum..99)
        require(ivOffsetMinimum in -31..31 && ivOffsetMaximum in ivOffsetMinimum..31)
        require(minimumLevel in 1..100 && maximumLevel in minimumLevel..100)
    }
}
