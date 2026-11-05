package com.pokeailday.gamesync.application

import com.pokeailday.battle.api.CombatEvent
import com.pokeailday.battle.api.HgssCombatEngine
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.BattleCatalogRules
import com.pokeailday.catalog.api.MoveDefinition
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.api.request.PvpActionRequest
import com.pokeailday.gamesync.domain.pvp.PvpMatch
import com.pokeailday.gamesync.domain.pvp.PvpParticipant
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Component
import org.springframework.web.server.ResponseStatusException
import java.nio.ByteBuffer
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.time.Instant
import java.util.Random
import java.util.UUID

@Component
class PvpTurnResolver(
    private val engine: HgssCombatEngine,
    private val catalog: BattleCatalog,
    private val items: WildCatalog,
) {
    fun validate(
        match: PvpMatch,
        owner: UUID,
        request: PvpActionRequest,
        stock: Map<String, Int>,
    ) {
        val participant = match.participant(owner)
        when (request.kind) {
            "MOVE" -> {
                if (request.item != null) invalid("INVALID_ACTION")
                val rules = catalog.get(match.rulesVersion).rules
                if (participant.pokemon.moves.all { it.pp == 0 }) {
                    if (request.moveSlot != -1) invalid("STRUGGLE_REQUIRED")
                } else {
                    val node = request.moveSlot?.let { participant.pokemon.moves.getOrNull(it) } ?: invalid("INVALID_MOVE")
                    if (node.pp <= 0 || !move(participant, request.moveSlot, rules).supported) invalid("MOVE_UNAVAILABLE")
                }
            }

            "ITEM" -> {
                val item =
                    items
                        .get(match.itemVersion)
                        .rules.items
                        .firstOrNull { it.id == request.item }
                        ?: invalid("INVALID_ITEM")
                RecoveryItemPolicy
                    .reason(item, participant.pokemon, stock[item.id] ?: 0, true, request.moveSlot)
                    ?.let(::invalid)
                if (item.ppRestore > 0 && request.moveSlot == null) invalid("CHOOSE_MOVE")
            }

            "FORFEIT" -> {
                if (request.item != null || request.moveSlot != null) invalid("INVALID_ACTION")
            }

            else -> {
                invalid("INVALID_ACTION")
            }
        }
    }

    fun resolve(
        match: PvpMatch,
        now: Instant,
    ) {
        val choices = match.choices()
        if (choices.any { it.request.kind == "FORFEIT" } || choices.size < 2) {
            val quitter = choices.firstOrNull { it.request.kind == "FORFEIT" }?.owner
            match.winner =
                if (quitter != null) {
                    match.participants.first { it.owner != quitter }.owner
                } else {
                    choices.singleOrNull()?.owner
                }
            match.status = "FINISHED"
            return
        }
        val rng = Random(turnSeed(match.seed, match.turn))
        val rules = catalog.get(match.rulesVersion).rules
        val first = match.participants[0]
        val second = match.participants[1]
        val a = choices.first { it.owner == first.owner }.request
        val b = choices.first { it.owner == second.owner }.request
        val aFirst =
            when {
                a.kind == "ITEM" && b.kind != "ITEM" -> {
                    true
                }

                b.kind == "ITEM" && a.kind != "ITEM" -> {
                    false
                }

                a.kind == "ITEM" -> {
                    rng.nextBoolean()
                }

                else -> {
                    engine.goesFirst(
                        first.fighter,
                        move(first, a.moveSlot!!, rules),
                        second.fighter,
                        move(second, b.moveSlot!!, rules),
                        rng,
                    )
                }
            }
        var escaped = false

        fun act(
            actor: PvpParticipant,
            target: PvpParticipant,
            action: PvpActionRequest,
        ) {
            if (escaped || actor.fighter.hp == 0 || target.fighter.hp == 0) return
            if (action.kind == "ITEM") {
                val item =
                    items
                        .get(match.itemVersion)
                        .rules.items
                        .first { it.id == action.item }
                val before = actor.fighter.hp
                when {
                    item.healingHP > 0 -> actor.fighter.hp = minOf(actor.fighter.maximumHP, actor.fighter.hp + item.healingHP)
                    item.curesStatus.isNotEmpty() -> actor.fighter.status = null
                    item.ppRestore > 0 -> actor.pokemon.moves[action.moveSlot!!].let { it.pp = minOf(it.maxPP, it.pp + item.ppRestore) }
                }
                actor.consumed[item.id] = Math.addExact(actor.consumed[item.id] ?: 0, 1)
                match.events.add(CombatEvent("recovery", actor.fighter.side, before, actor.fighter.hp, actor.fighter.maximumHP, item.name))
            } else {
                val result = engine.execute(actor.fighter, target.fighter, move(actor, action.moveSlot!!, rules), rules, rng, match.field)
                match.events.addAll(result.events)
                if (result.consumedPP && action.moveSlot >= 0) actor.pokemon.moves[action.moveSlot].pp--
                escaped = result.escaped
            }
        }
        if (aFirst) {
            act(first, second, a)
            act(second, first, b)
        } else {
            act(second, first, b)
            act(first, second, a)
        }
        if (!escaped && first.fighter.hp > 0 && second.fighter.hp > 0) {
            fun speed(p: PvpParticipant): Int = p.fighter.stat("speed") / if (p.fighter.status == "paralysis") 4 else 1
            val order =
                if (speed(first) > speed(second) || (speed(first) == speed(second) && rng.nextBoolean())) {
                    listOf(first, second)
                } else {
                    listOf(second, first)
                }
            match.events.addAll(engine.endRoundWeather(match.field, order.map { it.fighter }))
            for (p in order) {
                if (first.fighter.hp == 0 || second.fighter.hp == 0) break
                match.events.addAll(engine.endTurn(p.fighter))
            }
        }
        for (p in match.participants) {
            p.pokemon.hp = p.fighter.hp
            p.pokemon.status = p.fighter.status
        }
        if (escaped || match.participants.any { it.fighter.hp == 0 }) {
            match.status = "FINISHED"
            match.winner = if (escaped) null else match.participants.singleOrNull { it.fighter.hp > 0 }?.owner
        } else if (match.turn >= 500) {
            match.status = "FINISHED"
        } else {
            match.turn++
            match.deadline = now.plusSeconds(60)
        }
    }

    private fun move(
        p: PvpParticipant,
        slot: Int,
        rules: BattleCatalogRules,
    ): MoveDefinition {
        if (slot == -1 && p.pokemon.moves.all { it.pp == 0 }) return rules.move(165)
        val node = p.pokemon.moves[slot]
        return node.moveId?.let { rules.move(it) } ?: rules.moves.first { it.name == node.name }
    }

    private fun invalid(code: String): Nothing = throw ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, code)

    companion object {
        fun turnSeed(
            seed: String,
            turn: Int,
        ): Long =
            ByteBuffer
                .wrap(
                    MessageDigest.getInstance("SHA-256").digest("$seed:pvp-v1:$turn".toByteArray(StandardCharsets.UTF_8)),
                ).long
    }
}
