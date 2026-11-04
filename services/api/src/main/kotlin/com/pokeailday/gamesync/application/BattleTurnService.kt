package com.pokeailday.gamesync.application

import com.pokeailday.battle.api.CombatEvent
import com.pokeailday.battle.api.CombatantState
import com.pokeailday.battle.api.HgssCombatEngine
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.BattleCatalogRules
import com.pokeailday.catalog.api.MoveDefinition
import com.pokeailday.gamesync.api.response.BattleVisualEvent
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.JsonNode
import tools.jackson.databind.ObjectMapper
import tools.jackson.databind.node.ObjectNode
import java.time.Instant
import java.util.random.RandomGenerator

@Service
class BattleTurnService(
    private val catalogs: BattleCatalog,
    private val learning: MoveLearningService,
    private val engine: HgssCombatEngine,
    private val mapper: ObjectMapper,
) {
    private fun fail(message: String): Nothing = throw ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY, message)

    private fun tree(value: Any): JsonNode = mapper.readTree(mapper.writeValueAsString(value))

    private fun move(
        node: JsonNode,
        rules: BattleCatalogRules,
    ): MoveDefinition =
        rules.moves.firstOrNull {
            if (node.path("moveId").isNumber) it.id == node.path("moveId").asInt() else it.name == node.path("name").asText()
        } ?: fail("Unknown owned move")

    private fun fighter(
        node: JsonNode,
        side: String,
        battle: JsonNode,
        rules: BattleCatalogRules,
    ): CombatantState {
        val level =
            node
                .path("progression")
                .path("profile")
                .path("level")
                .asInt()
        val stored = node.path("serverStats").path("values")
        val stats = if (stored.isArray) stored.toList().map { it.asInt() } else listOf(20 + level * 2) + List(5) { level * 2 + 5 }
        val stages =
            battle
                .path("${side}Stages")
                .properties()
                .associate { it.key to it.value.asInt().coerceIn(-6, 6) }
                .toMutableMap()
        val conditions =
            battle
                .path("${side}Conditions")
                .properties()
                .associate { it.key to it.value.asInt() }
                .toMutableMap()
        val status = node.path("status").takeUnless { it.isNull || it.isMissingNode }?.asText()
        if (status != "sleep") conditions.remove("sleep")
        if (status != "poison") conditions.remove("toxic")
        return CombatantState(
            side,
            node
                .path("progression")
                .path("profile")
                .path("speciesName")
                .asText(),
            level,
            stats,
            rules.species(learning.dex(node)).types,
            node.path("hp").asInt(),
            status,
            stages,
            conditions,
        )
    }

    private fun visual(e: CombatEvent) =
        BattleVisualEvent(
            e.kind,
            e.side,
            e.hpBefore,
            e.hpAfter,
            e.maxHP,
            move = e.move,
            message = e.message,
            effectiveness = e.effectiveness,
            critical = e.critical,
            missed = e.missed,
            stat = e.stat,
            stages = e.stages,
        )

    fun turn(
        state: ObjectNode,
        selectedSlot: Int?,
        rng: RandomGenerator,
    ): List<BattleVisualEvent> {
        val battle = state.path("battle") as? ObjectNode ?: fail("No battle")
        val catalog = if (battle.path("rulesVersion").isString) catalogs.get(battle.path("rulesVersion").asText()) else catalogs.active()
        battle.put("rulesVersion", catalog.version)
        val rules = catalog.rules
        val playerNode = state.path("pokemon").first { it.path("id").asText().equals(state.path("activeID").asText(), true) } as ObjectNode
        val opponentNode = battle.path("wild") as ObjectNode
        val player = fighter(playerNode, "player", battle, rules)
        val opponent = fighter(opponentNode, "opponent", battle, rules)
        if (player.hp <= 0 || opponent.hp <= 0) fail("Battle participant fainted")
        val playerMoves = playerNode.path("moves").toList()
        val opponentMoves = opponentNode.path("moves").toList()
        val ownMoveNode = selectedSlot?.takeIf { it >= 0 }?.let { playerMoves.getOrNull(it) }
        val ownMove =
            if (selectedSlot == null) {
                null
            } else if (selectedSlot == -1) {
                if (playerMoves.any { it.path("pp").asInt() > 0 }) fail("Struggle is only available with no PP")
                rules.move(165)
            } else {
                val node = ownMoveNode ?: fail("Choose an owned move slot")
                if (node.path("pp").asInt() <= 0) fail("No PP")
                move(node, rules).also { if (!it.supported) fail("This move's special rules are not supported yet") }
            }
        val usable = opponentMoves.filter { it.path("pp").asInt() > 0 && move(it, rules).supported }
        val foeMoveNode = usable.takeIf { it.isNotEmpty() }?.let { it[rng.nextInt(it.size)] }
        val foeMove =
            foeMoveNode?.let { move(it, rules) } ?: if (opponentMoves.all { it.path("pp").asInt() <= 0 }) rules.move(165) else null
        val events = mutableListOf<BattleVisualEvent>()
        var escaped = false

        fun act(
            actor: CombatantState,
            target: CombatantState,
            technique: MoveDefinition?,
            node: JsonNode?,
        ) {
            if (actor.hp == 0 || target.hp == 0 || escaped) return
            if (technique == null) {
                events.add(
                    BattleVisualEvent(
                        "status",
                        actor.side,
                        actor.hp,
                        actor.hp,
                        actor.maximumHP,
                        message = "${actor.name}: 현재 지원되는 기술이 없어 행동할 수 없습니다.",
                    ),
                )
                return
            }
            val result = engine.execute(actor, target, technique, rules, rng)
            events.addAll(result.events.map(::visual))
            escaped = result.escaped
            if (result.consumedPP && node != null) (node as ObjectNode).put("pp", node.path("pp").asInt() - 1)
        }
        if (ownMove == null) {
            act(opponent, player, foeMove, foeMoveNode)
        } else if (foeMove == null || engine.goesFirst(player, ownMove, opponent, foeMove, rng)) {
            act(player, opponent, ownMove, ownMoveNode)
            act(opponent, player, foeMove, foeMoveNode)
        } else {
            act(opponent, player, foeMove, foeMoveNode)
            act(player, opponent, ownMove, ownMoveNode)
        }
        if (!escaped && player.hp > 0 && opponent.hp > 0) {
            events.addAll(engine.endTurn(player).map(::visual))
            events.addAll(engine.endTurn(opponent).map(::visual))
        }

        fun store(
            node: ObjectNode,
            fighter: CombatantState,
        ) {
            node.put("hp", fighter.hp)
            if (fighter.status == null) node.remove("status") else node.put("status", fighter.status)
            battle.set("${fighter.side}Stages", tree(fighter.stages))
            battle.set("${fighter.side}Conditions", tree(fighter.conditions))
        }
        store(playerNode, player)
        store(opponentNode, opponent)
        battle.put("log", events.lastOrNull { it.message != null }?.message ?: "배틀이 진행되었다.")
        if (escaped || player.hp == 0 || opponent.hp == 0) {
            state.remove("battle")
            state.put(
                "lastResolvedAt",
                Instant
                    .now()
                    .epochSecond - 978307200L,
            )
            state.put(
                "message",
                if (escaped) {
                    "포켓몬이 도망쳤다!"
                } else if (player.hp == 0) {
                    "대표 포켓몬이 쓰러졌다."
                } else {
                    "야생 포켓몬을 쓰러뜨렸다!"
                },
            )
        }
        return events
    }
}
