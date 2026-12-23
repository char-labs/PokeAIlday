package com.pokeailday.battle.domain
import com.pokeailday.battle.api.AbilityActivation
import com.pokeailday.battle.api.CombatEvent
import com.pokeailday.battle.api.CombatantState
import com.pokeailday.catalog.api.AbilityEffect
import com.pokeailday.catalog.api.MoveDefinition

/** Pure predicates are shared by execution, direct damage and opponent move evaluation. */
internal object AbilityInteractions {
    fun defensiveEffect(
        user: CombatantState,
        target: CombatantState,
    ): AbilityEffect =
        if (user.ability?.effect ==
            AbilityEffect.MOLD_BREAKER
        ) {
            AbilityEffect.UNSUPPORTED
        } else {
            target.ability?.effect ?: AbilityEffect.UNSUPPORTED
        }

    fun intercept(
        user: CombatantState,
        target: CombatantState,
        move: MoveDefinition,
    ): AbilityInterception {
        if (move.handler == "struggle" || !MoveAccuracyRules.aimsAtOpponent(move)) return AbilityInterception.NONE
        return when (defensiveEffect(user, target)) {
            AbilityEffect.LEVITATE -> {
                if (move.type == "ground" &&
                    move.damageClass != "status"
                ) {
                    AbilityInterception.IMMUNE
                } else {
                    AbilityInterception.NONE
                }
            }

            AbilityEffect.WATER_ABSORB, AbilityEffect.DRY_SKIN -> {
                if (move.type ==
                    "water"
                ) {
                    AbilityInterception.HEAL
                } else {
                    AbilityInterception.NONE
                }
            }

            AbilityEffect.VOLT_ABSORB -> {
                if (move.type == "electric") AbilityInterception.HEAL else AbilityInterception.NONE
            }

            AbilityEffect.FLASH_FIRE -> {
                if (move.type == "fire" &&
                    target.status != "freeze"
                ) {
                    AbilityInterception.BOOST
                } else {
                    AbilityInterception.NONE
                }
            }

            AbilityEffect.SOUNDPROOF -> {
                if (move.sound) AbilityInterception.IMMUNE else AbilityInterception.NONE
            }

            else -> {
                AbilityInterception.NONE
            }
        }
    }

    fun blocksCritical(
        user: CombatantState,
        target: CombatantState,
    ): Boolean = defensiveEffect(user, target) == AbilityEffect.CRITICAL_ARMOR

    fun adjustedPower(
        power: Int,
        user: CombatantState,
        target: CombatantState,
        move: MoveDefinition,
    ): Int {
        val boostedType =
            when (user.ability?.effect) {
                AbilityEffect.OVERGROW -> "grass"
                AbilityEffect.BLAZE -> "fire"
                AbilityEffect.TORRENT -> "water"
                AbilityEffect.SWARM -> "bug"
                else -> null
            }
        val boosted = boostedType == move.type && user.hp > 0 && user.hp * 3 <= user.maximumHP
        val technical = user.ability?.effect == AbilityEffect.TECHNICIAN && power <= 60 && move.handler != "struggle"
        val adjusted = if (boosted || technical) power.toLong() * 3 / 2 else power.toLong()
        val defense = defensiveEffect(user, target)
        return when {
            move.type == "fire" && defense == AbilityEffect.DRY_SKIN -> (adjusted * 5 / 4).toInt()
            move.type in setOf("fire", "ice") && defense == AbilityEffect.THICK_FAT -> maxOf(1, (adjusted / 2).toInt())
            else -> adjusted.toInt()
        }
    }

    fun blocksStatus(
        effect: AbilityEffect?,
        status: String,
    ): Boolean =
        when (effect) {
            AbilityEffect.IMMUNITY -> status == "poison"
            AbilityEffect.LIMBER -> status == "paralysis"
            AbilityEffect.INSOMNIA, AbilityEffect.VITAL_SPIRIT -> status == "sleep"
            AbilityEffect.MAGMA_ARMOR -> status == "freeze"
            AbilityEffect.WATER_VEIL -> status == "burn"
            AbilityEffect.OWN_TEMPO -> status == "confusion"
            else -> false
        }

    fun blocksDrop(
        effect: AbilityEffect,
        stat: String,
    ): Boolean =
        effect == AbilityEffect.CLEAR_BODY ||
            (effect == AbilityEffect.KEEN_EYE && stat == "accuracy") ||
            (effect == AbilityEffect.HYPER_CUTTER && stat == "attack")

    fun flashFireDamage(
        value: Long,
        user: CombatantState,
        move: MoveDefinition,
    ): Long =
        if (move.type == "fire" && user.ability?.effect == AbilityEffect.FLASH_FIRE &&
            user.conditions["flash-fire"] == 1
        ) {
            value * 3 / 2
        } else {
            value
        }

    fun event(
        target: CombatantState,
        before: Int,
        action: AbilityActivation,
    ): CombatEvent {
        val ability = requireNotNull(target.ability)
        val detail =
            when (action) {
                AbilityActivation.IMMUNE -> "공격이 통하지 않았다!"
                AbilityActivation.HEAL -> if (target.hp > before) "공격을 흡수해 HP를 회복했다!" else "공격을 흡수했다!"
                AbilityActivation.BOOST -> "불꽃의 힘이 강해졌다!"
                AbilityActivation.CRITICAL_BLOCK -> "급소를 보호했다!"
                AbilityActivation.WEATHER_HEAL -> "비를 맞아 HP를 회복했다!"
                AbilityActivation.WEATHER_DAMAGE -> "강한 햇살 때문에 피해를 입었다!"
            }
        return CombatEvent(
            "ability",
            target.side,
            before,
            target.hp,
            target.maximumHP,
            message = "${target.name}의 ${ability.displayName}! $detail",
            abilityId = ability.id,
            abilityName = ability.displayName,
            abilityAction = action,
        )
    }
}
