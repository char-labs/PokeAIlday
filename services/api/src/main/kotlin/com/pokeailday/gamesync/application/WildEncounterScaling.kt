package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.EncounterScaling
import java.util.random.RandomGenerator

object WildEncounterScaling {
    fun median(values: List<Int>): Int {
        require(values.isNotEmpty())
        val sorted = values.sorted()
        return if (sorted.size % 2 == 1) {
            sorted[sorted.size / 2]
        } else {
            (sorted[sorted.size / 2 - 1] + sorted[sorted.size / 2]) / 2
        }
    }

    fun generate(
        party: List<PartyIndividual>,
        policy: EncounterScaling,
        random: RandomGenerator,
    ): ScaledWildIndividual {
        require(party.isNotEmpty())

        fun sample(
            center: Int,
            lowerOffset: Int,
            upperOffset: Int,
            minimum: Int,
            maximum: Int,
        ): Int {
            val lower = (center + lowerOffset).coerceIn(minimum, maximum)
            val upper = (center + upperOffset).coerceIn(minimum, maximum)
            return random.nextInt(lower, upper + 1)
        }
        val knownIVs = party.mapNotNull { it.ivs }
        return ScaledWildIndividual(
            level =
                sample(
                    median(
                        party.map {
                            it.level
                        },
                    ),
                    policy.levelOffsetMinimum,
                    policy.levelOffsetMaximum,
                    policy.minimumLevel,
                    policy.maximumLevel,
                ),
            ivs =
                List(6) { stat ->
                    if (knownIVs.isEmpty()) {
                        random.nextInt(0, 32)
                    } else {
                        sample(median(knownIVs.map { it[stat] }), policy.ivOffsetMinimum, policy.ivOffsetMaximum, 0, 31)
                    }
                },
        )
    }
}
