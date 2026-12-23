package com.pokeailday.battle.domain

import com.pokeailday.battle.api.AbilityActivation
import com.pokeailday.battle.api.BattleFieldState
import com.pokeailday.battle.api.BattleWeather
import com.pokeailday.battle.api.CombatEvent
import com.pokeailday.battle.api.CombatReserves
import com.pokeailday.battle.api.CombatantState
import com.pokeailday.battle.api.HgssCombatEngine
import com.pokeailday.battle.api.MoveExecution
import com.pokeailday.catalog.api.AbilityEffect
import com.pokeailday.catalog.api.BattleCatalogRules
import com.pokeailday.catalog.api.MoveDefinition
import java.util.random.RandomGenerator

/** Pure single-move rules. Persistence, ownership and command receipts stay in the application adapter. */
class HgssCombatRules : HgssCombatEngine {
    companion object {
        val stageNames = listOf("attack", "defense", "special-attack", "special-defense", "speed", "accuracy", "evasion")

        fun staged(
            value: Int,
            stage: Int,
            base: Int = 2,
        ): Int {
            val s = stage.coerceIn(-6, 6)
            return (if (s >= 0) value.toLong() * (base + s) / base else value.toLong() * base / (base - s)).toInt().coerceAtLeast(1)
        }
    }

    override fun goesFirst(
        a: CombatantState,
        moveA: MoveDefinition,
        b: CombatantState,
        moveB: MoveDefinition,
        rng: RandomGenerator,
    ): Boolean {
        if (moveA.priority != moveB.priority) return moveA.priority > moveB.priority

        fun speed(p: CombatantState) = (p.stat("speed") / if (p.status == "paralysis") 4 else 1).coerceAtLeast(1)
        return if (speed(a) == speed(b)) rng.nextBoolean() else speed(a) > speed(b)
    }

    override fun execute(
        user: CombatantState,
        target: CombatantState,
        move: MoveDefinition,
        rules: BattleCatalogRules,
        rng: RandomGenerator,
        field: BattleFieldState,
    ): MoveExecution {
        require(move.supported) { "Unsupported move effect" }
        val events = mutableListOf<CombatEvent>()

        fun text(
            p: CombatantState,
            message: String,
        ) = events.add(CombatEvent("status", p.side, p.hp, p.hp, p.maximumHP, message = message))

        fun faint(p: CombatantState) {
            if (p.hp == 0) events.add(CombatEvent("faint", p.side, 0, 0, p.maximumHP))
        }

        fun change(
            p: CombatantState,
            stat: String,
            delta: Int,
        ) {
            if (delta < 0 && p === target && AbilityInteractions.blocksDrop(AbilityInteractions.defensiveEffect(user, p), stat)) {
                text(p, "능력치가 떨어지지 않았다!")
                return
            }
            val before = (p.stages[stat] ?: 0).coerceIn(-6, 6)
            val after = (before + delta).coerceIn(-6, 6)
            p.stages[stat] = after
            events.add(
                CombatEvent(
                    "stat",
                    p.side,
                    p.hp,
                    p.hp,
                    p.maximumHP,
                    move.displayName,
                    "${p.name}: $stat ${if (after == before) {
                        "변화 없음"
                    } else if (after > before) {
                        "+${after - before}"
                    } else {
                        "${after - before}"
                    }}",
                    stat = stat,
                    stages =
                        after - before,
                ),
            )
        }
        if (user.hp <= 0) return MoveExecution(false, emptyList())
        if (user.conditions.remove("flinch") != null) {
            text(user, "${user.name}은 풀죽어서 움직이지 못했다!")
            return MoveExecution(false, events)
        }
        if (user.status == "sleep") {
            val left = (user.conditions["sleep"] ?: (rng.nextInt(4) + 2)) - 1
            if (left > 0) {
                user.conditions["sleep"] = left
                text(user, "${user.name}은 잠들어 있다.")
                return MoveExecution(false, events)
            }
            user.status = null
            user.conditions.remove("sleep")
            text(user, "${user.name}이 잠에서 깨어났다!")
        }
        if (user.status == "freeze") {
            if (move.effectId == 126 || move.effectId == 254 || rng.nextInt(100) < 20) {
                user.status = null
                text(user, "얼음이 녹았다!")
            } else {
                text(user, "얼어서 움직이지 못한다!")
                return MoveExecution(false, events)
            }
        }
        if (user.status == "paralysis" && rng.nextInt(4) == 0) {
            text(user, "몸이 저려서 움직일 수 없다!")
            return MoveExecution(false, events)
        }
        user.conditions["confusion"]?.let { turns ->
            if (turns <= 1) {
                user.conditions.remove("confusion")
                text(user, "혼란이 풀렸다!")
            } else {
                user.conditions["confusion"] = turns - 1
                if (rng.nextInt(2) == 0) {
                    val before = user.hp
                    var amount = (2L * user.level / 5 + 2) * 40 * user.stat("attack") / user.stat("defense") / 50
                    if (user.status == "burn") amount /= 2
                    amount += 2
                    amount = (amount * rng.nextInt(85, 101) / 100).coerceAtLeast(1)
                    user.hp = (user.hp - amount.toInt()).coerceAtLeast(0)
                    events.add(CombatEvent("status", user.side, before, user.hp, user.maximumHP, message = "영문도 모른 채\n자신을 공격했다!"))
                    faint(user)
                    return MoveExecution(false, events)
                }
            }
        }

        fun abilityResult(interception: AbilityInterception): MoveExecution {
            val before = target.hp
            events.add(
                CombatEvent(
                    "move",
                    user.side,
                    before,
                    before,
                    target.maximumHP,
                    move.name,
                    "${user.name}의 ${move.displayName}!",
                    effectiveness = 0,
                ),
            )
            val action =
                when (interception) {
                    AbilityInterception.HEAL -> {
                        target.hp = minOf(target.maximumHP.toLong(), target.hp.toLong() + maxOf(1, target.maximumHP / 4)).toInt()
                        AbilityActivation.HEAL
                    }

                    AbilityInterception.BOOST -> {
                        if (target.conditions["flash-fire"] ==
                            1
                        ) {
                            AbilityActivation.IMMUNE
                        } else {
                            target.conditions["flash-fire"] = 1
                            AbilityActivation.BOOST
                        }
                    }

                    else -> {
                        AbilityActivation.IMMUNE
                    }
                }
            events.add(AbilityInteractions.event(target, before, action))
            return MoveExecution(true, events)
        }

        fun typeImmunity(): MoveExecution {
            events.add(CombatEvent("move", user.side, target.hp, target.hp, target.maximumHP, move.name, "효과가 없다!", effectiveness = 0))
            if (move.handler == "self-faint") {
                user.hp = 0
                faint(user)
            }
            return MoveExecution(true, events)
        }
        if (rules.abilities.isNotEmpty() && move.damageClass != "status" && move.handler != "struggle" &&
            rules.effectiveness(move.type, target.types) == 0
        ) {
            return typeImmunity()
        }
        val interception = AbilityInteractions.intercept(user, target, move)
        if (interception != AbilityInterception.NONE &&
            AbilityInteractions.defensiveEffect(user, target) == AbilityEffect.LEVITATE
        ) {
            return abilityResult(interception)
        }
        val accuracy = MoveAccuracyRules.evaluate(user, target, move, field)
        if (accuracy.requiresRoll && rng.nextInt(100) >= accuracy.percent) {
            events.add(
                CombatEvent(
                    "move",
                    user.side,
                    target.hp,
                    target.hp,
                    target.maximumHP,
                    move.name,
                    "${user.name}의 ${move.displayName}! 공격은 빗나갔다!",
                    missed = true,
                ),
            )
            return MoveExecution(true, events)
        }
        if (interception != AbilityInterception.NONE) return abilityResult(interception)
        if (move.handler == "escape") {
            text(user, "${user.name}은 도망쳤다!")
            return MoveExecution(true, events, true)
        }
        if (move.handler == "splash") {
            text(user, "그러나 아무 일도 일어나지 않았다!")
            return MoveExecution(true, events)
        }
        if (move.handler == "weather") {
            val weather =
                when (move.id) {
                    201 -> BattleWeather.SANDSTORM
                    240 -> BattleWeather.RAIN
                    241 -> BattleWeather.SUN
                    258 -> BattleWeather.HAIL
                    else -> error("Unknown weather move ${move.id}")
                }
            if (field.weather == weather) {
                text(user, "이미 같은 날씨여서 효과가 없었다!")
            } else {
                field.weather = weather
                field.remainingTurns = 5
                events.add(
                    CombatEvent(
                        "weather-start",
                        user.side,
                        user.hp,
                        user.hp,
                        user.maximumHP,
                        move = move.name,
                        message = weatherMessage(weather),
                        weather = weather.wireName,
                        weatherTurns = 5,
                    ),
                )
            }
            return MoveExecution(true, events)
        }
        if (move.handler ==
            "reset-stages"
        ) {
            user.stages.clear()
            target.stages.clear()
            text(user, "모든 능력치 변화가 원래대로 돌아갔다!")
            return MoveExecution(true, events)
        }
        if (move.handler ==
            "copy-stages"
        ) {
            user.stages.clear()
            user.stages.putAll(target.stages)
            text(user, "능력치 변화를 복사했다!")
            return MoveExecution(true, events)
        }
        if (move.handler.startsWith("swap-")) {
            val stats = if (move.handler == "swap-offense") listOf("attack", "special-attack") else listOf("defense", "special-defense")
            for (stat in stats) {
                val old =
                    user.stages[stat] ?: 0
                user.stages[stat] = target.stages[stat] ?: 0
                target.stages[stat] = old
            }
            text(user, "능력치 변화를 교환했다!")
            return MoveExecution(true, events)
        }
        if (move.handler in setOf("heal", "rest")) {
            if (move.handler == "rest" && AbilityInteractions.blocksStatus(user.ability?.effect, "sleep")) {
                text(user, "그러나 효과가 없었다!")
                return MoveExecution(true, events)
            }
            if (user.hp >= user.maximumHP) {
                text(user, "HP가 가득 차 있어 효과가 없었다!")
                return MoveExecution(true, events)
            }
            val before = user.hp
            val healing =
                if (move.id in setOf(234, 235, 236)) {
                    when (field.weather) {
                        BattleWeather.SUN -> user.maximumHP * 2 / 3
                        null -> user.maximumHP / 2
                        else -> user.maximumHP / 4
                    }
                } else {
                    user.maximumHP / 2
                }
            user.hp = if (move.handler == "rest") user.maximumHP else (user.hp + maxOf(1, healing)).coerceAtMost(user.maximumHP)
            if (move.handler == "rest") {
                user.status = "sleep"
                user.conditions.remove("toxic")
                user.conditions["sleep"] = 3
            }
            events.add(CombatEvent("recovery", user.side, before, user.hp, user.maximumHP, move.name, "${user.name}의 HP가 회복되었다!"))
            return MoveExecution(true, events)
        }
        if (move.handler in setOf("stage", "minimize", "swagger", "memento", "charge", "stockpile")) {
            val recipient = if (move.selfStats) user else target
            if (move.handler == "stockpile" && (user.conditions["stockpile"] ?: 0) >= 3) {
                text(user, "더는 비축할 수 없다!")
                return MoveExecution(true, events)
            }
            for (c in move.statChanges) change(recipient, c.stat, c.change)
            when (move.handler) {
                "minimize" -> {
                    user.conditions["minimize"] = 1
                }

                "stockpile" -> {
                    user.conditions["stockpile"] = (user.conditions["stockpile"] ?: 0) + 1
                }

                "swagger" -> {
                    if (!target.conditions.containsKey("confusion") &&
                        AbilityInteractions.defensiveEffect(user, target) != AbilityEffect.OWN_TEMPO
                    ) {
                        target.conditions["confusion"] = rng.nextInt(4) + 2
                        text(target, "혼란에 빠졌다!")
                    }
                }

                "charge" -> {
                    user.conditions["charge"] = 2
                }

                "memento" -> {
                    user.hp = 0
                    faint(user)
                }
            }
            return MoveExecution(true, events)
        }

        fun ailment(): Boolean {
            val status = move.ailment ?: return false
            if (!AilmentRules.canApply(target, move, field)) return false
            if (AbilityInteractions.blocksStatus(AbilityInteractions.defensiveEffect(user, target), status)) return false
            if (status == "confusion") {
                if (target.conditions.containsKey("confusion") ||
                    (move.damageClass != "status" && rng.nextInt(100) >= move.ailmentChance)
                ) {
                    return false
                }
                target.conditions["confusion"] = rng.nextInt(4) + 2
                text(target, "혼란에 빠졌다!")
                return true
            }
            if (move.damageClass != "status" && rng.nextInt(100) >= move.ailmentChance) return false
            target.status = status
            if (status == "sleep") target.conditions["sleep"] = rng.nextInt(4) + 2
            if (move.effectId == 203) target.conditions["toxic"] = 1
            text(target, "${target.name}: $status 상태가 되었다!")
            return true
        }
        if (move.handler == "ailment") {
            if (!ailment()) text(target, "그러나 효과가 없었다!")
            return MoveExecution(true, events)
        }
        val fixed = move.handler in setOf("fixed-level", "fixed-20", "fixed-40", "half-hp")
        val typeFactor = if (move.handler == "struggle") 100 else rules.effectiveness(move.type, target.types)
        val factor = if (fixed && typeFactor != 0) 100 else typeFactor
        if (factor == 0) return typeImmunity()
        val hits =
            if (user.ability?.effect == AbilityEffect.SKILL_LINK && move.handler == "multi") {
                MoveHitDistribution.MAXIMUM_HITS
            } else {
                MoveHitDistribution.roll(move, rng)
            }
        val criticalStage = move.critStage + if (user.ability?.effect == AbilityEffect.SUPER_LUCK) 1 else 0
        var totalDamage = 0
        var criticalArmorAnnounced = false
        for (hit in 0 until hits) {
            if (target.hp == 0) break
            val criticalRoll =
                !fixed && rng.nextInt(
                    when (criticalStage.coerceIn(0, 4)) {
                        0 -> 16
                        1 -> 8
                        2 -> 4
                        3 -> 3
                        else -> 2
                    },
                ) == 0
            val critical = criticalRoll && !AbilityInteractions.blocksCritical(user, target)
            if (criticalRoll && !critical && !criticalArmorAnnounced) {
                events.add(AbilityInteractions.event(target, target.hp, AbilityActivation.CRITICAL_BLOCK))
                criticalArmorAnnounced = true
            }
            val damage = damage(user, target, move, rules, rng.nextInt(85, 101), critical, field)
            val before = target.hp
            target.hp = (target.hp - damage).coerceAtLeast(0)
            totalDamage += before - target.hp
            events.add(
                CombatEvent(
                    "move",
                    user.side,
                    before,
                    target.hp,
                    target.maximumHP,
                    move.name,
                    "${user.name}의 ${move.displayName}!" +
                        when {
                            factor > 100 -> " 효과가 굉장했다! ${factor / 100}배"
                            factor < 100 -> " 효과가 별로인 듯하다…"
                            else -> ""
                        },
                    factor,
                    critical,
                ),
            )
            if (target.status == "freeze" && move.type == "fire") {
                target.status = null
                text(target, "얼음이 녹았다!")
            }
            ailment()
        }
        if (move.statChanges.isNotEmpty() && (target.hp > 0 || move.selfStats) && rng.nextInt(100) < move.statChance) {
            for (c in move.statChanges) change(if (move.selfStats) user else target, c.stat, c.change)
        }
        if (target.hp > 0 && move.flinchChance > 0 && rng.nextInt(100) < move.flinchChance &&
            AbilityInteractions.defensiveEffect(user, target) != AbilityEffect.INNER_FOCUS
        ) {
            target.conditions["flinch"] = 1
        }
        val before = user.hp
        if (move.drain > 0) user.hp = (user.hp + maxOf(1, totalDamage * move.drain / 100)).coerceAtMost(user.maximumHP)
        if (move.drain < 0 && (user.ability?.effect != AbilityEffect.ROCK_HEAD || move.handler == "struggle")) {
            user.hp = (user.hp - maxOf(1, totalDamage * -move.drain / 100)).coerceAtLeast(0)
        }
        if (move.handler == "struggle") user.hp = (user.hp - maxOf(1, user.maximumHP / 4)).coerceAtLeast(0)
        if (move.handler == "self-faint") user.hp = 0
        if (user.hp !=
            before
        ) {
            events.add(
                CombatEvent(
                    "recovery",
                    user.side,
                    before,
                    user.hp,
                    user.maximumHP,
                    message =
                        if (user.hp >
                            before
                        ) {
                            "HP를 흡수했다!"
                        } else {
                            "반동 피해를 입었다!"
                        },
                ),
            )
        }
        faint(target)
        faint(user)
        return MoveExecution(true, events)
    }

    override fun damage(
        user: CombatantState,
        target: CombatantState,
        move: MoveDefinition,
        rules: BattleCatalogRules,
        randomPercent: Int,
        critical: Boolean,
        field: BattleFieldState,
    ): Int {
        require(randomPercent in 85..100)
        if (AbilityInteractions.intercept(user, target, move) != AbilityInterception.NONE) return 0
        val effectiveCritical = critical && !AbilityInteractions.blocksCritical(user, target)
        if (rules.effectiveness(move.type, target.types) == 0 && move.handler != "struggle") return 0
        when (move.handler) {
            "fixed-level" -> return user.level

            "fixed-20" -> return 20

            "fixed-40" -> return 40

            "half-hp" -> return maxOf(
                1,
                target.hp / 2,
            )
        }
        val physical = move.damageClass == "physical"
        val attackName = if (physical) "attack" else "special-attack"
        val defenseName = if (physical) "defense" else "special-defense"
        val attackStage = user.stages[attackName] ?: 0
        val defenseStage = target.stages[defenseName] ?: 0
        val attack = staged(user.stats[if (physical) 1 else 3], if (effectiveCritical) maxOf(0, attackStage) else attackStage)
        var defense = staged(target.stats[if (physical) 2 else 4], if (effectiveCritical) minOf(0, defenseStage) else defenseStage)
        if (!physical && field.weather == BattleWeather.SANDSTORM && "rock" in target.types) defense = defense * 3 / 2
        if (move.handler == "self-faint") defense = maxOf(1, defense / 2)
        var power = AbilityInteractions.adjustedPower(move.power, user, target, move)
        if (move.effectId == 151 && target.conditions.containsKey("minimize")) power *= 2
        if (move.type == "electric" && user.conditions.containsKey("charge")) power *= 2
        var value = (2L * user.level / 5 + 2) * power * attack / defense / 50
        if (physical && user.status == "burn") value /= 2
        if (move.handler != "struggle") {
            if ((field.weather == BattleWeather.SUN && move.type == "fire") ||
                (field.weather == BattleWeather.RAIN && move.type == "water")
            ) {
                value = value * 3 / 2
            } else if ((field.weather == BattleWeather.SUN && move.type == "water") ||
                (field.weather == BattleWeather.RAIN && move.type == "fire")
            ) {
                value /= 2
            }
        }
        value = AbilityInteractions.flashFireDamage(value, user, move)
        value += 2
        if (effectiveCritical) value *= if (user.ability?.effect == AbilityEffect.SNIPER) 3 else 2
        value = value * randomPercent / 100
        if (move.type in user.types && move.handler != "struggle") {
            value = if (user.ability?.effect == AbilityEffect.ADAPTABILITY) value * 2 else value * 3 / 2
        }
        if (move.handler != "struggle") for (type in target.types) value = value * rules.effectiveness(move.type, listOf(type)) / 100
        return value.coerceIn(1, Int.MAX_VALUE.toLong()).toInt()
    }

    override fun endTurn(p: CombatantState): List<CombatEvent> {
        p.conditions.remove("flinch")
        p.conditions["charge"]?.let { if (it <= 1) p.conditions.remove("charge") else p.conditions["charge"] = it - 1 }
        if (p.hp == 0 || p.status !in setOf("poison", "burn")) return emptyList()
        val before = p.hp
        val toxic = p.conditions["toxic"]
        val amount = if (toxic != null) maxOf(1, p.maximumHP / 16) * toxic else maxOf(1, p.maximumHP / 8)
        p.hp = (p.hp - amount).coerceAtLeast(0)
        if (toxic != null) p.conditions["toxic"] = minOf(15, toxic + 1)
        val event = CombatEvent("status", p.side, before, p.hp, p.maximumHP, message = "${p.name}은 ${p.status} 피해를 입었다!")
        return listOf(event) + if (p.hp == 0) listOf(CombatEvent("faint", p.side, 0, 0, p.maximumHP)) else emptyList()
    }

    override fun endRoundWeather(
        field: BattleFieldState,
        fighters: List<CombatantState>,
        reserves: CombatReserves,
    ): List<CombatEvent> {
        val weather = field.weather ?: return emptyList()
        if (fighters.any { it.hp <= 0 }) return emptyList()
        field.remainingTurns -= 1
        if (field.remainingTurns <= 0) {
            field.weather = null
            field.remainingTurns = 0
            return listOf(
                CombatEvent("weather-end", "field", 0, 0, 0, message = "날씨가 원래대로 돌아왔다!", weather = weather.wireName, weatherTurns = 0),
            )
        }
        val events =
            mutableListOf(
                CombatEvent(
                    "weather-tick",
                    "field",
                    0,
                    0,
                    0,
                    message = weatherMessage(weather),
                    weather = weather.wireName,
                    weatherTurns = field.remainingTurns,
                ),
            )
        val immuneTypes =
            when (weather) {
                BattleWeather.HAIL -> setOf("ice")
                BattleWeather.SANDSTORM -> setOf("rock", "ground", "steel")
                else -> emptySet()
            }
        for (fighter in fighters) {
            if (weather in setOf(BattleWeather.RAIN, BattleWeather.SUN)) {
                if (fighter.ability?.effect == AbilityEffect.DRY_SKIN) {
                    val before = fighter.hp
                    val amount = maxOf(1, fighter.maximumHP / 8)
                    fighter.hp =
                        if (weather == BattleWeather.RAIN) {
                            minOf(fighter.maximumHP.toLong(), fighter.hp.toLong() + amount).toInt()
                        } else {
                            (fighter.hp - amount).coerceAtLeast(0)
                        }
                    if (fighter.hp != before) {
                        events.add(
                            AbilityInteractions.event(
                                fighter,
                                before,
                                if (weather == BattleWeather.RAIN) AbilityActivation.WEATHER_HEAL else AbilityActivation.WEATHER_DAMAGE,
                            ),
                        )
                    }
                    if (fighter.hp == 0) {
                        events.add(CombatEvent("faint", fighter.side, 0, 0, fighter.maximumHP))
                        if (!reserves.hasReplacement(fighter.side)) break
                    }
                }
                continue
            }
            if (fighter.types.any { it in immuneTypes }) continue
            val before = fighter.hp
            fighter.hp = (fighter.hp - maxOf(1, fighter.maximumHP / 16)).coerceAtLeast(0)
            events.add(
                CombatEvent(
                    "weather-damage",
                    fighter.side,
                    before,
                    fighter.hp,
                    fighter.maximumHP,
                    message = "${fighter.name}은 ${if (weather == BattleWeather.HAIL) "싸라기눈" else "모래바람"} 피해를 입었다!",
                    weather = weather.wireName,
                    weatherTurns = field.remainingTurns,
                ),
            )
            if (fighter.hp == 0) {
                events.add(CombatEvent("faint", fighter.side, 0, 0, fighter.maximumHP))
                if (!reserves.hasReplacement(fighter.side)) break
            }
        }
        return events
    }

    private fun weatherMessage(weather: BattleWeather): String =
        when (weather) {
            BattleWeather.SUN -> "햇살이 강하다!"
            BattleWeather.RAIN -> "비가 계속 내리고 있다!"
            BattleWeather.SANDSTORM -> "모래바람이 불고 있다!"
            BattleWeather.HAIL -> "싸라기눈이 내리고 있다!"
        }
}
