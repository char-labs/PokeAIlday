package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.PokemonNature

object PokemonStats {
    // Order: HP, attack, defense, special attack, special defense, speed.
    fun calculate(
        base: List<Int>,
        ivs: List<Int>,
        level: Int,
        nature: PokemonNature,
        effort: List<Int> = List(6) { 0 },
    ): List<Int> {
        require(base.size == 6 && ivs.size == 6 && ivs.all { it in 0..31 } && level in 1..100)
        require(effort.size == 6 && effort.all { it in 0..255 } && effort.sum() <= 510)
        return base.indices.map { stat ->
            val scaled = (2 * base[stat] + ivs[stat] + effort[stat] / 4) * level / 100
            if (stat == 0) {
                scaled + level + 10
            } else {
                val multiplier =
                    when {
                        nature.increasedStat == nature.decreasedStat -> 100
                        stat == nature.increasedStat -> 110
                        stat == nature.decreasedStat -> 90
                        else -> 100
                    }
                (scaled + 5) * multiplier / 100
            }
        }
    }

    fun captureThreshold(
        hp: Int,
        maximumHP: Int,
        rate: Int,
        multiplier: Int,
        status: String?,
    ): Int {
        require(maximumHP > 0 && hp in 1..maximumHP && rate in 1..255 && multiplier in 1..100)
        val denominator = 3L * maximumHP
        var a = (rate.toLong() * multiplier / 10) * (denominator - 2L * hp) / denominator
        a =
            when (status) {
                "sleep", "freeze" -> a * 2
                "paralysis", "burn", "poison" -> a * 15 / 10
                else -> a
            }
        if (a <= 0) return 0
        if (a >= 255) return 65536

        fun sqrt(value: Long): Long {
            var root = kotlin.math.sqrt(value.toDouble()).toLong()
            while ((root + 1) * (root + 1) <= value) root++
            while (root * root > value) root--
            return root
        }
        return (1048560 / sqrt(sqrt(16711680 / a))).toInt().coerceAtMost(65536)
    }
}
