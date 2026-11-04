package com.pokeailday.catalog.api

data class PokemonSpecies(val dexNumber: Int, val name: String, val baseStats: List<Int>, val captureRate: Int, val encounterWeight: Int)
data class PokemonNature(val name: String, val increasedStat: Int, val decreasedStat: Int)
data class BallOffer(val id: String, val name: String, val price: Int, val requiredBadges: Int, val requiredLevel: Int, val multiplierTenths: Int)
data class ItemOffer(val id: String, val name: String, val price: Int, val requiredBadges: Int, val requiredLevel: Int,
                     val healingHP: Int, val ppRestore: Int, val curesStatus: String, val ppUp: Boolean)
data class EncounterScaling(
    val levelOffsetMinimum: Int, val levelOffsetMaximum: Int,
    val ivOffsetMinimum: Int, val ivOffsetMaximum: Int,
    val minimumLevel: Int, val maximumLevel: Int,
) {
    init {
        require(levelOffsetMinimum in -99..99 && levelOffsetMaximum in levelOffsetMinimum..99)
        require(ivOffsetMinimum in -31..31 && ivOffsetMaximum in ivOffsetMinimum..31)
        require(minimumLevel in 1..100 && maximumLevel in minimumLevel..100)
    }
}
data class WildRules(
    val sourceRevision: String, val generation: Int, val ivMinimum: Int, val ivMaximum: Int,
    val initialMoney: Int, val maximumPokemonCount: Int, val encounterXP: Int, val cooldownSeconds: Int,
    val species: List<PokemonSpecies>, val natures: List<PokemonNature>, val balls: List<BallOffer>, val items: List<ItemOffer>,
    val encounterScaling: EncounterScaling? = null,
) {
    init {
        require(generation == 4 && ivMinimum == 0 && ivMaximum == 31)
        require(maximumPokemonCount in 1..6 && initialMoney >= 0 && encounterXP > 0 && cooldownSeconds >= 0)
        require(species.size == 151 && species.map { it.dexNumber }.toSet() == (1..151).toSet())
        require(species.all { it.baseStats.size == 6 && it.baseStats.all { s -> s in 1..255 } && it.captureRate in 1..255 && it.encounterWeight in 0..10000 })
        require(species.sumOf { it.encounterWeight } > 0)
        require(natures.size == 25 && natures.all { it.increasedStat in 1..5 && it.decreasedStat in 1..5 })
        require(balls.isNotEmpty() && balls.map { it.id }.distinct().size == balls.size)
        require(balls.all { it.price in 1..1000000 && it.requiredBadges in 0..8 && it.requiredLevel in 1..100 && it.multiplierTenths in 1..100 })
        require(items.map { it.id }.distinct().size == items.size && items.none { item -> balls.any { it.id == item.id } })
        require(items.all { it.price in 1..1000000 && it.requiredBadges in 0..8 && it.requiredLevel in 1..100 && it.healingHP in 0..9999 && it.ppRestore in 0..9999 && it.curesStatus in setOf("", "all", "sleep", "freeze", "paralysis", "burn", "poison") })
        require(natures.map { it.increasedStat to it.decreasedStat }.toSet().size == 25)
    }
}
data class PublishedWildCatalog(val version: String, val rules: WildRules)
interface WildCatalog {
    fun active(): PublishedWildCatalog
    fun get(version: String): PublishedWildCatalog
}
