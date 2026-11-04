package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.ItemOffer
import com.pokeailday.gamesync.domain.snapshot.SavePokemon

object RecoveryItemPolicy {
    fun reason(
        item: ItemOffer,
        target: SavePokemon,
        quantity: Int,
        inBattle: Boolean,
        moveSlot: Int? = null,
    ): String? {
        if (quantity <= 0) return "NO_STOCK"
        if (target.hp <= 0) return "FAINTED"
        if (inBattle && item.ppUp) return "NOT_IN_BATTLE"
        if (item.healingHP > 0) return if (target.hp < target.maximumHP()) null else "FULL_HP"
        if (item.curesStatus.isNotEmpty()) {
            return if (target.status != null &&
                (item.curesStatus == "all" || target.status == item.curesStatus)
            ) {
                null
            } else {
                "NO_MATCHING_STATUS"
            }
        }
        if (item.ppRestore > 0 || item.ppUp) {
            if (moveSlot ==
                null
            ) {
                return if (target.moves.indices.any {
                        reason(
                            item,
                            target,
                            quantity,
                            inBattle,
                            it,
                        ) == null
                    }
                ) {
                    null
                } else {
                    "NO_ELIGIBLE_MOVE"
                }
            }
            val move = target.moves.getOrNull(moveSlot) ?: return "INVALID_MOVE"
            return if (item.ppUp) {
                if (move.ppUps < 3) null else "MAX_PP_UPS"
            } else if (move.pp < move.maxPP) {
                null
            } else {
                "FULL_PP"
            }
        }
        return "NO_EFFECT"
    }

    fun options(
        item: ItemOffer,
        target: SavePokemon,
        quantity: Int,
        inBattle: Boolean,
    ): RecoveryTargetOption {
        val moves =
            if (item.ppRestore > 0 || item.ppUp) {
                target.moves.mapIndexed { slot, move ->
                    val reason = reason(item, target, quantity, inBattle, slot)
                    RecoveryMoveOption(slot, move.name, move.pp, move.maxPP, reason == null, reason)
                }
            } else {
                emptyList()
            }
        val reason = reason(item, target, quantity, inBattle)
        return RecoveryTargetOption(target.id, reason == null, reason, moves)
    }
}
