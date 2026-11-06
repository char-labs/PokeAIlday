package com.pokeailday.catalog.api

import java.util.random.RandomGenerator

/** Pure selection; the caller commits its returned counter together with the encounter receipt. */
object BadgeEncounterSelector {
    fun select(
        rules: WildRules,
        badgeTier: Int,
        caughtDexNumbers: Set<Int>,
        nonLegendaryCount: Int,
        rng: RandomGenerator,
    ): BadgeEncounterChoice {
        require(badgeTier in 0..8 && caughtDexNumbers.all { it in 1..151 })
        val policy = rules.badgeEncounterPolicy
        if (policy == null) {
            return BadgeEncounterChoice(weighted(rules.species, { it.encounterWeight }, rng), 2, 0, false, null)
        }
        require(nonLegendaryCount in 0 until policy.legendaryGuarantee)
        val eligible = policy.species.filter { it.minimumBadges <= badgeTier && it.weight > 0 }.sortedBy { it.dexNumber }
        val legendary = eligible.filter { it.category == EncounterRarity.L }
        val uncaughtLegendary = legendary.filter { it.dexNumber !in caughtDexNumbers }
        val guaranteed = uncaughtLegendary.isNotEmpty() && nonLegendaryCount == policy.legendaryGuarantee - 1
        val group =
            if (guaranteed) {
                EncounterRarity.L
            } else {
                val tier = policy.tiers.single { it.badgeCount == badgeTier }
                val groups = tier.basisPoints.entries.sortedBy { it.key.ordinal }
                weighted(groups, { it.value }, rng).key
            }
        val candidates =
            if (group == EncounterRarity.L && uncaughtLegendary.isNotEmpty()) {
                uncaughtLegendary
            } else {
                eligible.filter { it.category == group }
            }
        val selected = weighted(candidates, { it.weight }, rng)
        val counter =
            if (uncaughtLegendary.isEmpty() || group == EncounterRarity.L) {
                0
            } else {
                nonLegendaryCount + 1
            }
        return BadgeEncounterChoice(
            rules.species.single { it.dexNumber == selected.dexNumber },
            selected.minimumLevel,
            counter,
            guaranteed,
            policy.version,
        )
    }

    private fun <T> weighted(
        candidates: List<T>,
        weight: (T) -> Int,
        rng: RandomGenerator,
    ): T {
        val total = candidates.sumOf(weight)
        require(total > 0) { "No eligible encounter candidates" }
        var roll = rng.nextInt(total)
        for (candidate in candidates) {
            roll -= weight(candidate)
            if (roll < 0) return candidate
        }
        error("Encounter weights did not exhaust the roll")
    }
}
