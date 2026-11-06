package com.pokeailday.gamesync.application

import com.pokeailday.battle.api.BattleAbilities
import com.pokeailday.battle.api.BattleFieldState
import com.pokeailday.battle.api.BattleWeather
import com.pokeailday.battle.api.CombatEvent
import com.pokeailday.battle.api.CombatReserves
import com.pokeailday.battle.api.CombatantState
import com.pokeailday.battle.api.HgssCombatEngine
import com.pokeailday.battle.api.OpponentMoveOption
import com.pokeailday.battle.api.OpponentMovePolicy
import com.pokeailday.battle.api.OpponentMoveSelector
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.BattleCatalogRules
import com.pokeailday.catalog.api.MoveDefinition
import com.pokeailday.gamesync.api.response.BattleVisualEvent
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveBattle
import com.pokeailday.gamesync.domain.snapshot.SaveMove
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveWeather
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.web.server.ResponseStatusException
import java.time.Instant
import java.util.random.RandomGenerator

@Service
class BattleTurnService(
    private val catalogs: BattleCatalog,
    private val learning: MoveLearningService,
    private val engine: HgssCombatEngine,
    private val opponentMovesSelector: OpponentMoveSelector,
) {
    private fun fail(message: String): Nothing = throw ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, message)

    private fun move(
        node: SaveMove,
        rules: BattleCatalogRules,
    ): MoveDefinition =
        rules.moves.firstOrNull {
            if (node.moveId != null) it.id == node.moveId else it.name == node.name
        } ?: fail("Unknown owned move")

    private fun fighter(
        node: SavePokemon,
        side: String,
        battle: SaveBattle,
        rules: BattleCatalogRules,
    ): CombatantState {
        val level = node.level()
        val stats = node.serverStats?.values ?: (listOf(20 + level * 2) + List(5) { level * 2 + 5 })
        val storedStages = if (side == "player") battle.playerStages else battle.opponentStages
        val stages = storedStages.orEmpty().mapValues { it.value.coerceIn(-6, 6) }.toMutableMap()
        val conditions = (if (side == "player") battle.playerConditions else battle.opponentConditions).orEmpty().toMutableMap()
        if (node.status != "sleep") conditions.remove("sleep")
        if (node.status != "poison") conditions.remove("toxic")
        return CombatantState(
            side,
            node.progression.profile.speciesName,
            level,
            stats,
            rules.species(learning.dex(node)).types,
            node.hp,
            node.status,
            stages,
            conditions,
            BattleAbilities.resolve(node.ability?.abilityId, rules),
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
            weather = e.weather,
            weatherTurns = e.weatherTurns,
            abilityId = e.abilityId,
            abilityName = e.abilityName,
            abilityAction = e.abilityAction,
        )

    fun turn(
        state: GameSaveState,
        selectedSlot: Int?,
        rng: RandomGenerator,
        resolveBattle: Boolean = true,
    ): List<BattleVisualEvent> {
        val battle = state.battle ?: fail("No battle")
        val catalog = battle.rulesVersion?.let { catalogs.get(it) } ?: catalogs.active()
        battle.rulesVersion = catalog.version
        val rules = catalog.rules
        val field =
            BattleFieldState(
                battle.weather?.let { BattleWeather.valueOf(it.kind.uppercase()) },
                battle.weather?.remainingTurns ?: 0,
            )
        val playerNode = state.activePokemon() ?: fail("Choose an active Pokémon")
        val opponentNode = battle.wild
        val player = fighter(playerNode, "player", battle, rules)
        val opponent = fighter(opponentNode, "opponent", battle, rules)
        if (player.hp <= 0 || opponent.hp <= 0) fail("Battle participant fainted")
        val playerMoves = playerNode.moves
        val opponentMoves = opponentNode.moves
        val ownMoveNode = selectedSlot?.takeIf { it >= 0 }?.let { playerMoves.getOrNull(it) }
        val ownMove =
            if (selectedSlot == null) {
                null
            } else if (selectedSlot == -1) {
                val hasUsablePP =
                    playerMoves.any {
                        it.pp > 0 &&
                            (
                                battle.gym == null ||
                                    move(it, rules).let { technique -> technique.supported && technique.handler != "escape" }
                            )
                    }
                if (hasUsablePP) fail("Struggle is only available with no usable PP")
                rules.move(165)
            } else {
                val node = ownMoveNode ?: fail("Choose an owned move slot")
                if (node.pp <= 0) fail("No PP")
                move(node, rules).also {
                    if (!it.supported) fail("This move's special rules are not supported yet")
                    if (battle.gym != null && it.handler == "escape") fail("That technique cannot be used to escape a gym battle")
                }
            }
        val foeMoveNode =
            when (battle.opponentPolicy ?: OpponentMovePolicy.LEGACY_RANDOM) {
                OpponentMovePolicy.EXPECTED_DAMAGE -> {
                    val choices =
                        opponentMoves.mapIndexedNotNull { slot, node ->
                            val technique = move(node, rules)
                            if (node.pp > 0 && (battle.gym == null || technique.handler != "escape")) {
                                OpponentMoveOption(slot, technique, node.pp)
                            } else {
                                null
                            }
                        }
                    opponentMovesSelector.select(opponent, player, choices, rules, rng, field)?.let { opponentMoves[it.slot] }
                }

                OpponentMovePolicy.LEGACY_RANDOM -> {
                    val usable =
                        opponentMoves.filter {
                            val technique = move(it, rules)
                            it.pp > 0 && technique.supported && (battle.gym == null || technique.handler != "escape")
                        }
                    usable.takeIf { it.isNotEmpty() }?.let { it[rng.nextInt(it.size)] }
                }

                else -> {
                    fail("Unsupported opponent move policy")
                }
            }
        val foeMove =
            foeMoveNode?.let { move(it, rules) } ?: if (opponentMoves.all { it.pp <= 0 }) rules.move(165) else null
        val events = mutableListOf<BattleVisualEvent>()
        var escaped = false

        fun act(
            actor: CombatantState,
            target: CombatantState,
            technique: MoveDefinition?,
            node: SaveMove?,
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
                        message = "${actor.name}: 현재 사용할 수 있는 효과적인 기술이 없습니다.",
                    ),
                )
                return
            }
            val result = engine.execute(actor, target, technique, rules, rng, field)
            events.addAll(result.events.map(::visual))
            escaped = result.escaped
            if (result.consumedPP && node != null) node.pp -= 1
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
        val gymChallenge = battle.gym
        val reserves =
            if (gymChallenge == null) {
                CombatReserves()
            } else {
                CombatReserves(
                    player = state.pokemon.count { it.hp > 0 && it.id != playerNode.id },
                    opponent = gymChallenge.remainingOpponents.count { it.hp > 0 },
                )
            }

        fun teamAlive(fighter: CombatantState): Boolean = fighter.hp > 0 || reserves.hasReplacement(fighter.side)

        if (!escaped && teamAlive(player) && teamAlive(opponent)) {
            fun speed(fighter: CombatantState): Int = (fighter.stat("speed") / if (fighter.status == "paralysis") 4 else 1).coerceAtLeast(1)

            val living = listOf(player, opponent).filter { it.hp > 0 }
            val order =
                if (living.size == 2 && speed(player) == speed(opponent)) {
                    if (rng.nextBoolean()) living else living.reversed()
                } else {
                    living.sortedByDescending(::speed)
                }
            events.addAll(engine.endRoundWeather(field, order, reserves).map(::visual))
            for (fighter in order) {
                if (!teamAlive(player) || !teamAlive(opponent)) break
                events.addAll(engine.endTurn(fighter).map(::visual))
            }
        }
        battle.weather = field.weather?.let { SaveWeather(it.wireName, field.remainingTurns) }

        fun store(
            node: SavePokemon,
            fighter: CombatantState,
        ) {
            node.hp = fighter.hp
            node.status = fighter.status
            if (fighter.side == "player") {
                battle.playerStages = fighter.stages
                battle.playerConditions = fighter.conditions
            } else {
                battle.opponentStages = fighter.stages
                battle.opponentConditions = fighter.conditions
            }
        }
        store(playerNode, player)
        store(opponentNode, opponent)
        battle.log = events.lastOrNull { it.message != null }?.message ?: "배틀이 진행되었다."
        if (resolveBattle && battle.gym == null && (escaped || player.hp == 0 || opponent.hp == 0)) {
            state.battle = null
            state.lastResolvedAt = (Instant.now().epochSecond - 978307200L).toDouble()
            state.message =
                if (escaped) {
                    "포켓몬이 도망쳤다!"
                } else if (player.hp == 0) {
                    "대표 포켓몬이 쓰러졌다."
                } else {
                    "야생 포켓몬을 쓰러뜨렸다!"
                }
        }
        return events
    }
}
