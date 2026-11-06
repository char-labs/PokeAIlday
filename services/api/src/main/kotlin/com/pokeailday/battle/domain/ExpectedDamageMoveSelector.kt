package com.pokeailday.battle.domain
import com.pokeailday.battle.api.BattleFieldState
import com.pokeailday.battle.api.BattleWeather
import com.pokeailday.battle.api.CombatantState
import com.pokeailday.battle.api.HgssCombatEngine
import com.pokeailday.battle.api.OpponentMoveChoice
import com.pokeailday.battle.api.OpponentMoveOption
import com.pokeailday.battle.api.OpponentMoveSelector
import com.pokeailday.catalog.api.BattleCatalogRules
import com.pokeailday.catalog.api.MoveDefinition
import java.util.random.RandomGenerator

class ExpectedDamageMoveSelector(
    private val engine: HgssCombatEngine,
) : OpponentMoveSelector {
    override fun select(
        user: CombatantState,
        target: CombatantState,
        options: List<OpponentMoveOption>,
        rules: BattleCatalogRules,
        rng: RandomGenerator,
        field: BattleFieldState,
    ): OpponentMoveChoice? {
        if (user.hp <= 0 || target.hp <= 0) return null
        val usable = options.filter { it.pp > 0 && it.move.supported }
        val scores =
            usable
                .filter { it.move.damageClass != "status" }
                .map { option ->
                    val move = option.move
                    val accuracy = MoveAccuracyRules.evaluate(user, target, move, field).percent
                    val type = rules.effectiveness(move.type, target.types)
                    val effectiveness =
                        if (move.handler == "struggle" ||
                            (type > 0 && move.handler in setOf("fixed-level", "fixed-20", "fixed-40", "half-hp"))
                        ) {
                            100
                        } else {
                            type
                        }
                    OpponentMoveScore(option, expectedDamageUnits(user, target, move, rules, field) * accuracy, effectiveness, accuracy)
                }.filter { it.weightedDamageUnits > 0 }
        val comparator =
            compareBy<OpponentMoveScore> {
                it.weightedDamageUnits
            }.thenBy { it.effectiveness }.thenBy { it.accuracy }.thenBy { it.option.move.priority }
        val candidates =
            scores.ifEmpty {
                usable.filter { usefulUtility(user, target, it.move, field) }.map {
                    OpponentMoveScore(it, 0, 100, MoveAccuracyRules.evaluate(user, target, it.move, field).percent)
                }
            }
        val best = candidates.maxWithOrNull(comparator) ?: return null
        val ties = candidates.filter { comparator.compare(it, best) == 0 }
        val selected = if (ties.size == 1) best else ties[rng.nextInt(ties.size)]
        return OpponentMoveChoice(
            selected.option.slot,
            selected.weightedDamageUnits.toDouble() / (pow16(MoveHitDistribution.MAXIMUM_HITS) * 8 * 100),
            selected.effectiveness,
            selected.accuracy,
        )
    }

    private fun expectedDamageUnits(
        user: CombatantState,
        target: CombatantState,
        move: MoveDefinition,
        rules: BattleCatalogRules,
        field: BattleFieldState,
    ): Long {
        val damage = (85..100).map { engine.damage(user, target, move, rules, it, false, field) }
        if (damage.all { it == 0 }) return 0
        val weights = MoveHitDistribution.weights(move)
        var outcomes = mapOf(0 to 1L)
        var total = 0L
        for (hits in 1..weights.keys.max()) {
            val next = mutableMapOf<Int, Long>()
            for ((lost, ways) in outcomes) {
                for (hit in damage) {
                    val capped = minOf(target.hp.toLong(), lost.toLong() + hit).toInt()
                    next[capped] = (next[capped] ?: 0) + ways
                }
            }
            outcomes = next
            val weight = weights[hits] ?: continue
            total +=
                outcomes.entries.sumOf { (lost, ways) -> lost.toLong() * ways } * pow16(MoveHitDistribution.MAXIMUM_HITS - hits) * weight
        }
        return total
    }

    private fun pow16(exponent: Int): Long = 1L shl (4 * exponent)

    private fun usefulUtility(
        user: CombatantState,
        target: CombatantState,
        move: MoveDefinition,
        field: BattleFieldState,
    ): Boolean {
        if (move.damageClass != "status" || AbilityInteractions.intercept(user, target, move) != AbilityInterception.NONE) return false
        return when (move.handler) {
            "heal", "rest" -> {
                user.hp < user.maximumHP
            }

            "ailment" -> {
                AilmentRules.canApply(target, move, field)
            }

            "stage", "minimize", "swagger", "memento", "charge", "stockpile" -> {
                val recipient = if (move.selfStats) user else target
                val changes =
                    move.statChanges.any {
                        val current = recipient.stages[it.stat] ?: 0
                        (current + it.change).coerceIn(-6, 6) != current
                    }
                (move.handler != "stockpile" || (user.conditions["stockpile"] ?: 0) < 3) &&
                    (changes || (move.handler == "swagger" && !target.conditions.containsKey("confusion")))
            }

            "reset-stages" -> {
                user.stages.values.any { it < 0 } || target.stages.values.any { it > 0 }
            }

            "copy-stages" -> {
                HgssCombatRules.stageNames.any { (target.stages[it] ?: 0) > (user.stages[it] ?: 0) }
            }

            "swap-offense", "swap-defense" -> {
                val stats = if (move.handler == "swap-offense") listOf("attack", "special-attack") else listOf("defense", "special-defense")
                stats.any { (target.stages[it] ?: 0) > (user.stages[it] ?: 0) }
            }

            "weather" -> {
                when (move.id) {
                    201 -> BattleWeather.SANDSTORM
                    240 -> BattleWeather.RAIN
                    241 -> BattleWeather.SUN
                    258 -> BattleWeather.HAIL
                    else -> null
                }.let { it != null && it != field.weather }
            }

            "escape" -> {
                true
            }

            else -> {
                false
            }
        }
    }
}
