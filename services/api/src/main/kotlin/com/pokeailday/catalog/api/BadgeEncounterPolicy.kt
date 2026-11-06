package com.pokeailday.catalog.api

/** Immutable product policy. Percentages are group shares, not per-species weights. */
data class BadgeEncounterPolicy(
    val version: String,
    val legendaryGuarantee: Int,
    val species: List<BadgeEncounterSpecies>,
    val tiers: List<BadgeEncounterTier>,
) {
    init {
        require(version.isNotBlank() && legendaryGuarantee in 1..10000)
        require(species.size == 151 && species.map { it.dexNumber }.toSet() == (1..151).toSet())
        require(species.all { it.minimumBadges in 0..8 && it.minimumLevel in 2..100 && it.weight in 0..10000 })
        require(species.all { (it.category == EncounterRarity.G) == (it.weight == 0) })
        require(tiers.size == 9 && tiers.map { it.badgeCount }.toSet() == (0..8).toSet())
        val groups = EncounterRarity.entries.filter { it != EncounterRarity.G }.toSet()
        require(
            tiers.all { tier ->
                tier.basisPoints.keys == groups && tier.basisPoints.values.all { it in 0..10000 } &&
                    tier.basisPoints.values.sum() == 10000
            },
        )
        for (tier in tiers) {
            require(
                tier.basisPoints.all { (group, share) ->
                    share == 0 || species.any { it.category == group && it.minimumBadges <= tier.badgeCount && it.weight > 0 }
                },
            ) { "An active encounter group has no eligible species" }
        }
        require(species.filter { it.category == EncounterRarity.L }.map { it.dexNumber }.toSet() == setOf(144, 145, 146, 150))
        require(species.filter { it.category == EncounterRarity.G }.map { it.dexNumber } == listOf(151))
        require(species.filter { it.dexNumber in setOf(144, 145, 146) }.all { it.minimumBadges == 7 && it.minimumLevel == 50 })
        require(species.single { it.dexNumber == 150 }.let { it.minimumBadges == 8 && it.minimumLevel == 70 })
        require(tiers.filter { it.badgeCount < 7 }.all { it.basisPoints.getValue(EncounterRarity.L) == 0 })
    }
}
