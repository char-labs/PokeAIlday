package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.BallOffer
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.GameCommandConflict
import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.response.BattlePresentation
import com.pokeailday.gamesync.api.response.BattleVisualEvent
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.infrastructure.GameCommandReceipt
import com.pokeailday.gamesync.infrastructure.GameCommandReceiptStore
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import org.springframework.context.ApplicationEventPublisher
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.JsonNode
import tools.jackson.databind.ObjectMapper
import tools.jackson.databind.node.ObjectNode
import java.security.SecureRandom
import java.time.Instant
import java.util.UUID

@Service
class GameCommandService(
    private val saves: GameSaveRepository,
    private val receipts: GameCommandReceiptStore,
    private val mapper: ObjectMapper,
    private val catalog: WildCatalog,
    private val policy: GamePolicyService,
    private val learning: MoveLearningService,
    private val turns: BattleTurnService,
    private val battleCatalog: BattleCatalog,
    private val events: ApplicationEventPublisher,
) {
    private val random = SecureRandom()

    private fun fail(reason: String): Nothing = throw ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY, reason)

    private fun tree(value: Any): JsonNode = mapper.readTree(mapper.writeValueAsString(value))

    fun recoveryOptions(
        owner: UUID,
        item: String,
    ): RecoveryOptions {
        val save = saves.find(owner) ?: fail("No game save")
        val offer =
            catalog
                .active()
                .rules.items
                .firstOrNull { it.id == item } ?: fail("Unknown recovery item")
        val stacks = save.state.path("inventory").path("stacks")
        val quantity =
            if (stacks.isArray) {
                stacks
                    .toList()
                    .chunked(2)
                    .firstOrNull { it.size == 2 && it[0].asText() == item }
                    ?.get(1)
                    ?.asInt()
                    ?: 0
            } else {
                stacks.path(item).asInt()
            }
        val battle = save.state.path("battle")
        return RecoveryOptions(
            item,
            save.version,
            save.state.path("pokemon").toList().map {
                RecoveryItemPolicy.options(offer, it, quantity, !battle.isNull && !battle.isMissingNode)
            },
        )
    }

    @Transactional
    fun execute(
        owner: UUID,
        request: GameCommandRequest,
    ): GameSaveResponse {
        saves.lock(owner)
        val signature = mapper.writeValueAsString(request)
        val receipt = receipts.find(owner, request.commandId)
        if (receipt != null) {
            if (receipt.first != signature) fail("Command ID reused with different arguments")
            return mapper.readValue(receipt.second, GameSaveResponse::class.java)
        }
        val current = saves.find(owner, lock = true) ?: fail("Create a game save before issuing commands")
        if (request.expectedVersion != current.version) throw GameCommandConflict(current)
        val state = tree(current.state) as ObjectNode
        for (pokemon in state.path("pokemon")) {
            val metadata = pokemon.path("serverStats") as? ObjectNode ?: continue
            val versioned = catalog.get(metadata.path("catalogVersion").asText()).rules
            val profile = pokemon.path("progression").path("profile")
            val species = versioned.species.firstOrNull { it.name == profile.path("speciesName").asText() } ?: fail("Unknown species")
            val nature = versioned.natures.firstOrNull { it.name == metadata.path("nature").asText() } ?: fail("Unknown nature")
            val stats =
                PokemonStats.calculate(
                    species.baseStats,
                    metadata.path("ivs").toList().map {
                        it.asInt()
                    },
                    profile.path("level").asInt(),
                    nature,
                )
            val oldMax = metadata.path("values")[0].asInt()
            val hp = pokemon.path("hp").asInt()
            metadata.set("values", tree(stats))
            metadata.put("dexNumber", species.dexNumber)
            metadata.put("captureRate", species.captureRate)
            (pokemon as ObjectNode).put("hp", if (hp == 0) 0 else (hp + stats[0] - oldMax).coerceIn(1, stats[0]))
        }
        learning.reconcile(state)
        val active =
            state.path("pokemon").firstOrNull { it.path("id").asText().equals(state.path("activeID").asText(), true) }
                ?: fail("Choose an active Pokémon")
        val level =
            active
                .path("progression")
                .path("profile")
                .path("level")
                .asInt()
        val visualPlayer = tree(active)
        val visualOpponent =
            state
                .path("battle")
                .path("wild")
                .takeUnless { it.isMissingNode || it.isNull }
                ?.let { tree(it) }
        val visualEvents = mutableListOf<BattleVisualEvent>()

        fun maximum(pokemon: JsonNode): Int =
            pokemon
                .path("serverStats")
                .path("values")
                .get(0)
                ?.asInt()
                ?: (
                    20 + pokemon
                        .path("progression")
                        .path("profile")
                        .path("level")
                        .asInt() * 2
                )
        if (level !in 1..100) fail("Invalid active Pokémon level")
        if (request.action in setOf("capture", "strike", "startBattle") &&
            active.path("hp").asInt() <= 0
        ) {
            fail("Recover your Pokémon first")
        }
        val published = catalog.active()
        val rules = published.rules
        val maximumPokemonCount = policy.maximumPokemonCount
        val roster = state.path("pokemon").toList().toMutableList()
        val stacks = mutableMapOf<String, Int>()
        val rawStacks = state.path("inventory").path("stacks")
        if (rawStacks.isArray) rawStacks.toList().chunked(2).forEach { if (it.size == 2) stacks[it[0].asText()] = it[1].asInt() }
        if (rawStacks.isObject) rawStacks.properties().forEach { stacks[it.key] = it.value.asInt() }

        fun pending(): Boolean = !state.path("pendingCapturedPokemon").isNull && !state.path("pendingCapturedPokemon").isMissingNode

        fun hasBattle(): Boolean = !state.path("battle").isNull && !state.path("battle").isMissingNode
        var message = ""
        when (request.action) {
            "refreshLearning" -> { /* Reconciled above from the accepted server save. */ }

            "learnMove" -> {
                learning.choose(
                    state,
                    request.pokemonId?.toString() ?: fail("Choose a Pokémon"),
                    request.item?.toIntOrNull() ?: fail("Choose a pending move"),
                    request.moveSlot ?: fail("Choose a slot or decline"),
                )
            }

            "purchase" -> {
                val offer =
                    rules.balls.firstOrNull { it.id == request.item }
                        ?: rules.items.firstOrNull { it.id == request.item }?.let {
                            BallOffer(it.id, it.name, it.price, it.requiredBadges, it.requiredLevel, 0)
                        } ?: fail("Unknown item")
                if (level < offer.requiredLevel || state.path("earnedGymBadges").size() < offer.requiredBadges) fail("Ball is locked")
                val money = state.path("money").asInt()
                if (money < offer.price) fail("Insufficient funds")
                state.put("money", money - offer.price)
                stacks[offer.id] = Math.addExact(stacks[offer.id] ?: 0, 1)
                message = "Bought ${offer.name}."
            }

            "encounter" -> {
                if (hasBattle() || pending()) fail("Finish the current encounter first")
                val existing = state.path("pendingEncounter")
                if (!existing.isNull && !existing.isMissingNode) fail("Encounter already exists")
                if (state.path("encounterXP").asInt() < rules.encounterXP) fail("Not enough encounter XP")
                val now = Instant.now().epochSecond - 978307200L
                val resolved = state.path("lastResolvedAt")
                if (resolved.isNumber && now - resolved.asDouble() < rules.cooldownSeconds) fail("Encounter cooldown")
                var roll = random.nextInt(rules.species.sumOf { it.encounterWeight })
                val species =
                    rules.species.first {
                        roll -= it.encounterWeight
                        roll < 0
                    }
                val scaled =
                    rules.encounterScaling?.let { scaling ->
                        WildEncounterScaling.generate(
                            roster.map { member ->
                                val storedIVs = member.path("serverStats").path("ivs")
                                PartyIndividual(
                                    member
                                        .path("progression")
                                        .path("profile")
                                        .path("level")
                                        .asInt(),
                                    if (storedIVs.isMissingNode || storedIVs.isNull) null else storedIVs.toList().map { it.asInt() },
                                )
                            },
                            scaling,
                            random,
                        )
                    }
                val ivs = scaled?.ivs ?: List(6) { random.nextInt(rules.ivMinimum, rules.ivMaximum + 1) }
                val nature = rules.natures[random.nextInt(rules.natures.size)]
                val wildLevel = scaled?.level ?: (level - 1).coerceIn(2, 100)
                val stats = PokemonStats.calculate(species.baseStats, ivs, wildLevel, nature)
                val pokemon =
                    mapOf(
                        "id" to UUID.randomUUID().toString().uppercase(),
                        "hp" to stats[0],
                        "progression" to
                            mapOf(
                                "profile" to mapOf("speciesName" to species.name, "level" to wildLevel, "experience" to wildLevel * 100),
                                "learnedMoves" to emptyList<String>(),
                                "processedTokenCount" to 0,
                                "queuedLevelUps" to emptyList<Int>(),
                                "suppressesEvolutionForCurrentBatch" to false,
                            ),
                        "moves" to
                            listOf(
                                mapOf("name" to "Tackle", "power" to 40, "pp" to 35, "maxPP" to 35, "basePP" to 35, "ppUps" to 0),
                            ),
                        "serverStats" to
                            mapOf(
                                "catalogVersion" to published.version,
                                "dexNumber" to species.dexNumber,
                                "ivs" to ivs,
                                "nature" to nature.name,
                                "values" to stats,
                                "captureRate" to species.captureRate,
                            ),
                    )
                val generated = tree(pokemon) as ObjectNode
                learning.adopt(generated)
                state.set("pendingEncounter", tree(mapOf("pokemon" to generated, "createdAt" to now)))
                state.put("encounterXP", state.path("encounterXP").asInt() - rules.encounterXP)
                message = "Wild ${species.name} appeared!"
            }

            "startBattle" -> {
                if (hasBattle() || pending() || roster.size > maximumPokemonCount) fail("Cannot start battle")
                if (active.path("moves").toList().none { it.path("supported").asBoolean(true) && it.path("pp").asInt() > 0 } &&
                    active.path("moves").toList().any { it.path("pp").asInt() > 0 }
                ) {
                    fail("Choose a Pokémon with a supported technique")
                }
                val wild = state.path("pendingEncounter").path("pokemon")
                if (wild.isMissingNode || wild.path("serverStats").isMissingNode) fail("No server encounter")
                state.set(
                    "battle",
                    tree(
                        mapOf(
                            "wild" to wild,
                            "log" to "Wild Pokémon appeared!",
                            "captureAttempts" to 0,
                            "rulesVersion" to battleCatalog.active().version,
                        ),
                    ),
                )
                state.remove("pendingEncounter")
            }

            "capture" -> {
                if (pending()) fail("Resolve roster capacity first")
                val battle = state.path("battle") as? ObjectNode ?: fail("No battle")
                val wild = battle.path("wild") as ObjectNode
                val metadata = wild.path("serverStats")
                if (metadata.isMissingNode || wild.path("hp").asInt() <= 0) fail("No living server encounter")
                val ball =
                    catalog
                        .get(metadata.path("catalogVersion").asText())
                        .rules.balls
                        .firstOrNull { it.id == request.item }
                        ?: fail("Unknown ball")
                val count = stacks[ball.id] ?: 0
                if (count <= 0) fail("No ball in inventory")
                stacks[ball.id] = count - 1
                val threshold =
                    PokemonStats.captureThreshold(
                        wild.path("hp").asInt(),
                        metadata.path("values")[0].asInt(),
                        metadata.path("captureRate").asInt(),
                        ball.multiplierTenths,
                        wild.path("status").asText(),
                    )
                var shakes = 0
                while (shakes < 4 && random.nextInt(65536) < threshold) shakes++
                visualEvents.add(
                    BattleVisualEvent(
                        "capture",
                        "opponent",
                        wild.path("hp").asInt(),
                        wild.path("hp").asInt(),
                        maximum(wild),
                        move = ball.id,
                        shakes = shakes,
                        caught = shakes == 4,
                    ),
                )
                battle.put("captureAttempts", battle.path("captureAttempts").asInt() + 1)
                if (shakes == 4) {
                    wild.put("hp", metadata.path("values")[0].asInt())
                    if (roster.size < maximumPokemonCount) roster.add(wild) else state.set("pendingCapturedPokemon", wild)
                    state.remove("battle")
                    state.put("lastResolvedAt", Instant.now().epochSecond - 978307200L)
                    message = "Caught Pokémon with ${ball.name}!"
                } else {
                    battle.put("log", "${ball.name} shook $shakes times. Pokémon broke free!")
                }
            }

            "strike" -> {
                visualEvents.addAll(turns.turn(state, request.item?.toIntOrNull() ?: fail("Choose a move slot"), random))
            }

            "runAway" -> {
                if (hasBattle()) fail("Finish the battle first")
                state.remove("pendingEncounter")
                state.put("lastResolvedAt", Instant.now().epochSecond - 978307200L)
            }

            "useItem" -> {
                val offer = rules.items.firstOrNull { it.id == request.item } ?: fail("Unknown item")
                if ((stacks[offer.id] ?: 0) <= 0) fail("No item in inventory")
                val target =
                    (
                        if (request.pokemonId == null) {
                            active
                        } else {
                            roster.firstOrNull {
                                it.path("id").asText().equals(request.pokemonId.toString(), true)
                            }
                        }
                    ) as? ObjectNode ?: fail("Pokémon not owned")
                RecoveryItemPolicy.reason(offer, target, stacks[offer.id] ?: 0, hasBattle(), request.moveSlot)?.let { fail(it) }
                val targetLevel =
                    target
                        .path("progression")
                        .path("profile")
                        .path("level")
                        .asInt()
                val hpBeforeItem = target.path("hp").asInt()
                val maxHP =
                    target
                        .path("serverStats")
                        .path("values")
                        .get(0)
                        ?.asInt() ?: (20 + targetLevel * 2)
                when {
                    offer.healingHP > 0 -> {
                        if (target.path("hp").asInt() >= maxHP) fail("HP is already full")
                        target.put("hp", (target.path("hp").asInt() + offer.healingHP).coerceAtMost(maxHP))
                    }

                    offer.curesStatus.isNotEmpty() -> {
                        val status = target.path("status")
                        if (!status.isString ||
                            (offer.curesStatus != "all" && status.asText() != offer.curesStatus)
                        ) {
                            fail("Item has no effect")
                        }
                        target.remove("status")
                    }

                    offer.ppRestore > 0 || offer.ppUp -> {
                        val moves = target.path("moves").toList()
                        val move =
                            (
                                request.moveSlot?.let { moves.getOrNull(it) }
                                    ?: if (request.moveSlot == null &&
                                        !offer.ppUp
                                    ) {
                                        moves.firstOrNull { it.path("pp").asInt() < it.path("maxPP").asInt() }
                                    } else {
                                        null
                                    }
                            ) as? ObjectNode
                                ?: fail("No move requires PP recovery")
                        if (offer.ppUp) {
                            val ups = move.path("ppUps").asInt()
                            if (ups >= 3) fail("Maximum PP Ups reached")
                            val base = if (move.path("basePP").isNumber) move.path("basePP").asInt() else move.path("maxPP").asInt()
                            val maximum = base + base / 5 * (ups + 1)
                            move.put("basePP", base)
                            move.put("ppUps", ups + 1)
                            move.put("pp", move.path("pp").asInt() + maximum - move.path("maxPP").asInt())
                            move.put("maxPP", maximum)
                        } else {
                            if (move.path("pp").asInt() >= move.path("maxPP").asInt()) fail("PP is already full")
                            move.put("pp", (move.path("pp").asInt() + offer.ppRestore).coerceAtMost(move.path("maxPP").asInt()))
                        }
                    }

                    else -> {
                        fail("Item has no effect")
                    }
                }
                stacks[offer.id] = stacks.getValue(offer.id) - 1
                if (hasBattle() && target.path("id") == active.path("id")) {
                    visualEvents.add(BattleVisualEvent("recovery", "player", hpBeforeItem, target.path("hp").asInt(), maxHP, offer.name))
                }
                message = "Used ${offer.name}."
            }

            "rest" -> {
                if (hasBattle()) fail("Cannot rest during battle")
                val now = Instant.now().epochSecond - 978307200L
                val previous = state.path("lastFreeRestAt")
                if (previous.isNumber && now - previous.asDouble() < rules.cooldownSeconds) fail("Rest cooldown")
                (active as ObjectNode).put(
                    "hp",
                    active
                        .path("serverStats")
                        .path("values")
                        .get(0)
                        ?.asInt() ?: (20 + level * 2),
                )
                active.path("moves").forEach { (it as ObjectNode).put("pp", it.path("maxPP").asInt()) }
                state.put("lastFreeRestAt", now)
            }

            "release" -> {
                if (hasBattle()) fail("Cannot release during battle")
                val captured = state.path("pendingCapturedPokemon")
                val target = request.pokemonId?.toString() ?: fail("Choose a Pokémon")
                if (!pending()) {
                    if (roster.size <= maximumPokemonCount ||
                        !roster.removeIf { it.path("id").asText().equals(target, true) }
                    ) {
                        fail("No excess owned Pokémon")
                    }
                    if (state.path("activeID").asText().equals(target, true)) state.put("activeID", roster.first().path("id").asText())
                } else if (!captured.path("id").asText().equals(target, true)) {
                    val removed = roster.removeIf { it.path("id").asText().equals(target, true) }
                    if (!removed) fail("Pokémon not owned")
                    roster.add(captured)
                    if (state.path("activeID").asText().equals(target, true)) state.put("activeID", captured.path("id").asText())
                }
                state.remove("pendingCapturedPokemon")
            }

            else -> {
                fail("Unsupported command")
            }
        }
        // Capture/medicine consume one opponent turn; strike already resolves both ordered actions.
        if (request.action in setOf("capture", "useItem") && hasBattle()) {
            visualEvents.addAll(turns.turn(state, null, random))
            if (!hasBattle()) message = ""
        }
        state.set("pokemon", tree(roster))
        state.set("inventory", tree(mapOf("stacks" to stacks.filterValues { it > 0 }.flatMap { listOf(it.key, it.value) })))
        state.put("serverAuthority", true)
        if (message.isNotEmpty()) state.put("message", message)
        val saved = saves.save(owner, current.version + 1, current.schemaVersion, tree(state))
        val result =
            if (visualOpponent != null && visualEvents.isNotEmpty()) {
                saved.copy(presentation = BattlePresentation(request.commandId, visualPlayer, visualOpponent, visualEvents))
            } else {
                saved
            }
        receipts.save(
            GameCommandReceipt(
                ownerId = owner,
                commandId = request.commandId,
                request = signature,
                response = mapper.writeValueAsString(result),
            ),
        )
        events.publishEvent(GameSaveChanged(UUID.randomUUID(), owner, saved.version, saved.updatedAt))
        return result
    }
}
