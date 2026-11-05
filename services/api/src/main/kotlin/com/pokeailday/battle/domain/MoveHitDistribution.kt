package com.pokeailday.battle.domain
import com.pokeailday.catalog.api.MoveDefinition
import java.util.random.RandomGenerator

internal object MoveHitDistribution {
    const val MAXIMUM_HITS = 5

    /** Numerators over eight; also used by the execution roll to keep preview and execution aligned. */
    fun weights(move: MoveDefinition): Map<Int, Int> =
        when (move.handler) {
            "double" -> mapOf(2 to 8)
            "multi" -> mapOf(2 to 3, 3 to 3, 4 to 1, 5 to 1)
            else -> mapOf(1 to 8)
        }

    fun roll(
        move: MoveDefinition,
        rng: RandomGenerator,
    ): Int {
        val weights = weights(move)
        if (weights.size == 1) return weights.keys.first()
        var roll = rng.nextInt(8)
        for ((hits, weight) in weights) {
            if (roll < weight) return hits
            roll -= weight
        }
        error("Invalid hit distribution")
    }
}
