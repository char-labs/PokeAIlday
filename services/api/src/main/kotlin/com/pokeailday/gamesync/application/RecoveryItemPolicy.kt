package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.ItemOffer
import tools.jackson.databind.JsonNode

object RecoveryItemPolicy {
    fun reason(
        item: ItemOffer,
        target: JsonNode,
        quantity: Int,
        inBattle: Boolean,
        moveSlot: Int? = null,
    ): String? {
        if (quantity <= 0) return "NO_STOCK"
        if (target.path("hp").asInt() <= 0) return "FAINTED"
        if (inBattle && item.ppUp) return "NOT_IN_BATTLE"
        if (item.healingHP > 0) {
            val level =
                target
                    .path("progression")
                    .path("profile")
                    .path("level")
                    .asInt()
            val maxHP =
                target
                    .path("serverStats")
                    .path("values")
                    .get(0)
                    ?.asInt() ?: (20 + level * 2)
            return if (target.path("hp").asInt() < maxHP) null else "FULL_HP"
        }
        if (item.curesStatus.isNotEmpty()) {
            val status = target.path("status")
            return if (status.isString && (item.curesStatus == "all" || status.asText() == item.curesStatus)) null else "NO_MATCHING_STATUS"
        }
        if (item.ppRestore > 0 || item.ppUp) {
            val moves = target.path("moves").toList()
            if (moveSlot ==
                null
            ) {
                return if (moves.indices.any { reason(item, target, quantity, inBattle, it) == null }) null else "NO_ELIGIBLE_MOVE"
            }
            val move = moves.getOrNull(moveSlot) ?: return "INVALID_MOVE"
            return if (item.ppUp) {
                if (move.path("ppUps").asInt() < 3) null else "MAX_PP_UPS"
            } else if (move.path("pp").asInt() < move.path("maxPP").asInt()) {
                null
            } else {
                "FULL_PP"
            }
        }
        return "NO_EFFECT"
    }

    fun options(
        item: ItemOffer,
        target: JsonNode,
        quantity: Int,
        inBattle: Boolean,
    ): RecoveryTargetOption {
        val moves =
            if (item.ppRestore > 0 || item.ppUp) {
                target.path("moves").toList().mapIndexed { slot, move ->
                    val reason = reason(item, target, quantity, inBattle, slot)
                    RecoveryMoveOption(
                        slot,
                        move.path("name").asText(),
                        move.path("pp").asInt(),
                        move.path("maxPP").asInt(),
                        reason == null,
                        reason,
                    )
                }
            } else {
                emptyList()
            }
        val reason = reason(item, target, quantity, inBattle)
        return RecoveryTargetOption(target.path("id").asText(), reason == null, reason, moves)
    }
}
