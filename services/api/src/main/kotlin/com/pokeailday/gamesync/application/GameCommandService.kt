package com.pokeailday.gamesync.application

import com.pokeailday.battle.api.OpponentMovePolicy
import com.pokeailday.catalog.api.BadgeEncounterSelector
import com.pokeailday.catalog.api.BallOffer
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.GameCommandConflict
import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.response.BattlePresentation
import com.pokeailday.gamesync.api.response.BattleVisualEvent
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.domain.GymProgressPolicy
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveBattle
import com.pokeailday.gamesync.domain.snapshot.SaveEncounter
import com.pokeailday.gamesync.domain.snapshot.SaveIndividualStats
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.infrastructure.GameCommandReceipt
import com.pokeailday.gamesync.infrastructure.GameCommandReceiptStore
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import com.pokeailday.gamesync.infrastructure.pvp.PvpRepository
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import org.springframework.context.ApplicationEventPublisher
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import org.springframework.web.server.ResponseStatusException
import java.security.SecureRandom
import java.time.Instant
import java.util.UUID

@Service
class GameCommandService(
    private val saves: GameSaveRepository,
    private val receipts: GameCommandReceiptStore,
    private val codec: GameSnapshotCodec,
    private val catalog: WildCatalog,
    private val policy: GamePolicyService,
    private val learning: MoveLearningService,
    private val turns: BattleTurnService,
    private val battleCatalog: BattleCatalog,
    private val growth: ActivityGrowthService,
    private val events: ApplicationEventPublisher,
    private val pvp: PvpRepository,
    private val gyms: GymChallengeService,
) {
    private val random = SecureRandom()

    private fun fail(reason: String): Nothing = throw ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, reason)

    private fun now(): Double = (Instant.now().epochSecond - 978307200L).toDouble()

    fun createEncounter(state: GameSaveState) {
        val published = catalog.active()
        val rules = published.rules
        val roster = state.pokemon
        val level = state.activePokemon()?.level() ?: fail("Choose an active Pokémon")
        if (state.battle != null || state.pendingCapturedPokemon != null) fail("Finish the current encounter first")
        if (state.pendingEncounter != null) fail("Encounter already exists")
        if (state.encounterXP < rules.encounterXP) fail("Not enough encounter XP")
        val now = now()
        val coolingDown = state.lastResolvedAt?.let { now - it < rules.encounterCooldownSeconds } == true
        if (coolingDown) fail("Encounter cooldown")
        val selection =
            BadgeEncounterSelector.select(
                rules,
                GymProgressPolicy.tier(state),
                state.caughtSpecies.toSet(),
                state.legendaryEncounterCount,
                random,
            )
        val species = selection.species
        val scaled =
            rules.encounterScaling?.let { scaling ->
                WildEncounterScaling.generate(roster.map { PartyIndividual(it.level(), it.serverStats?.ivs) }, scaling, random)
            }
        val ivs = scaled?.ivs ?: List(6) { random.nextInt(rules.ivMinimum, rules.ivMaximum + 1) }
        val nature = rules.natures[random.nextInt(rules.natures.size)]
        val wildLevel = maxOf(scaled?.level ?: (level - 1).coerceIn(2, 100), selection.minimumLevel)
        val stats = PokemonStats.calculate(species.baseStats, ivs, wildLevel, nature)
        val generated =
            SavePokemon(
                id = UUID.randomUUID().toString().uppercase(),
                hp = stats[0],
                progression = SaveProgression(profile = SaveProfile(species.name, wildLevel, (wildLevel * 100).toLong())),
                serverStats =
                    SaveIndividualStats(
                        published.version,
                        species.dexNumber,
                        ivs.toMutableList(),
                        nature.name,
                        stats.toMutableList(),
                        species.captureRate,
                    ),
            )
        learning.adopt(generated, abilityRandom = random)
        state.pendingEncounter = SaveEncounter(generated, now)
        state.legendaryEncounterCount = selection.nextNonLegendaryCount
        state.encounterXP = 0
        state.encounterProgressRemainder = 0
        state.encounterEpochId = null
        state.encounterNotificationClaimed = false
    }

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
        return RecoveryOptions(
            item,
            save.version,
            save.state.pokemon.map {
                RecoveryItemPolicy.options(offer, it, save.state.inventory.stacks[item] ?: 0, save.state.battle != null)
            },
        )
    }

    @Transactional
    fun execute(
        owner: UUID,
        request: GameCommandRequest,
        deviceId: UUID? = null,
    ): GameSaveResponse {
        saves.lock(owner)
        val signature = codec.serialize(request)
        receipts.find(owner, request.commandId)?.let { receipt ->
            if (receipt.first.startsWith("activity:")) fail("Command ID belongs to an activity batch")
            if (!codec.matchesRequest(receipt.first, request)) fail("Command ID reused with different arguments")
            return codec.response(receipt.second)
        }
        val current = saves.find(owner, lock = true) ?: fail("Create a game save before issuing commands")
        pvp.requireAvailable(owner)
        if (request.expectedVersion != current.version) throw GameCommandConflict(current)
        if (current.state.activitySyncVersion > 0) {
            if (deviceId == null) fail("An authenticated device is required")
            if (current.state.battle != null &&
                request.action in setOf("strike", "capture", "useItem", "runAway", "switchGym", "forfeitGym")
            ) {
                if (current.state.battleControlDeviceId != deviceId.toString() ||
                    request.controlGeneration != current.state.battleControlGeneration
                ) {
                    throw GameCommandConflict(current)
                }
            }
        }
        val state = codec.copy(current.state)
        val previousGymTier = GymProgressPolicy.tier(state)
        policy.normalizeEncounterProgress(state)
        for (pokemon in state.pokemon) {
            val metadata = pokemon.serverStats ?: continue
            val rules = catalog.get(metadata.catalogVersion).rules
            val species = rules.species.firstOrNull { it.name == pokemon.progression.profile.speciesName } ?: fail("Unknown species")
            val nature = rules.natures.firstOrNull { it.name == metadata.nature } ?: fail("Unknown nature")
            val stats = PokemonStats.calculate(species.baseStats, metadata.ivs, pokemon.level(), nature)
            val oldMax = metadata.values[0]
            metadata.values = stats.toMutableList()
            metadata.dexNumber = species.dexNumber
            metadata.captureRate = species.captureRate
            pokemon.hp = if (pokemon.hp == 0) 0 else (pokemon.hp + stats[0] - oldMax).coerceIn(1, stats[0])
        }
        learning.reconcile(state)
        for (owned in state.pokemon) {
            owned.serverStats?.dexNumber?.let { if (it !in state.caughtSpecies) state.caughtSpecies.add(it) }
        }
        val active = state.activePokemon() ?: fail("Choose an active Pokémon")
        val level = active.level()
        val visualPlayer =
            codec.copy(
                if (request.action == "switchGym") {
                    state.pokemon.firstOrNull { it.id.equals(request.pokemonId?.toString(), true) } ?: active
                } else {
                    active
                },
            )
        val visualOpponent = state.battle?.wild?.let { codec.copy(it) }
        val visualWeather = state.battle?.weather?.let { codec.copy(it) }
        val visualGymId = state.battle?.gym?.gymId
        val visualEvents = mutableListOf<BattleVisualEvent>()
        if (level !in 1..100) fail("Invalid active Pokémon level")
        if (request.action in setOf("capture", "strike", "startBattle") && active.hp <= 0) fail("Recover your Pokémon first")
        val published = catalog.active()
        val rules = published.rules
        val maximumPokemonCount = policy.maximumPokemonCount
        val roster = state.pokemon
        val stacks = state.inventory.stacks
        var message = ""
        if (state.battle?.gym != null && request.action in setOf("capture", "runAway", "purchase", "refreshLearning")) {
            fail("This action is unavailable during a gym challenge")
        }
        if (state.battle?.gym?.awaitingSwitch == true && request.action !in setOf("switchGym", "forfeitGym", "takeControl")) {
            fail("Choose a living Pokémon before continuing the gym challenge")
        }
        when (request.action) {
            "startGym" -> {
                gyms.start(state, request.item, random)
                if (state.activitySyncVersion > 0) {
                    state.battleControlDeviceId = deviceId?.toString()
                    state.battleControlGeneration = Math.addExact(state.battleControlGeneration, 1L)
                }
            }

            "switchGym" -> {
                visualEvents.addAll(gyms.switchPokemon(state, request.pokemonId?.toString() ?: fail("Choose a Pokémon"), random))
            }

            "forfeitGym" -> {
                gyms.forfeit(state)
            }

            "takeControl" -> {
                if (state.battle == null || deviceId == null) fail("No battle to continue")
                state.battleControlDeviceId = deviceId.toString()
                state.battleControlGeneration = Math.addExact(state.battleControlGeneration, 1L)
            }

            "claimEncounterNotification" -> {
                if (state.pendingEncounter == null || state.encounterNotificationClaimed) fail("No unclaimed encounter notification")
                state.encounterNotificationClaimed = true
            }

            "chooseActive" -> {
                if (state.battle != null) fail("Cannot switch during battle")
                val selected = request.pokemonId?.toString() ?: fail("Choose a Pokémon")
                state.activeID = roster.firstOrNull { it.id.equals(selected, true) }?.id ?: fail("Pokémon not owned")
                state.activityRemainder = state.activePokemon()?.progression?.remainingTokens ?: 0
            }

            "acceptEvolution" -> {
                if (state.battle != null) fail("Finish the battle first")
                growth.acceptEvolution(state, request.pokemonId?.toString())
                learning.reconcile(state)
            }

            "cancelEvolution" -> {
                if (state.battle != null) fail("Finish the battle first")
                growth.cancelEvolution(state, request.pokemonId?.toString())
            }

            "refreshLearning" -> {
                Unit
            }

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
                    rules.balls.firstOrNull { it.id == request.item } ?: rules.items.firstOrNull { it.id == request.item }?.let {
                        BallOffer(it.id, it.name, it.price, it.requiredBadges, it.requiredLevel, 0)
                    } ?: fail("Unknown item")
                if (level < offer.requiredLevel || GymProgressPolicy.tier(state) < offer.requiredBadges) fail("Ball is locked")
                if (state.money < offer.price) fail("Insufficient funds")
                state.money -= offer.price
                stacks[offer.id] = Math.addExact(stacks[offer.id] ?: 0, 1)
                message = "Bought ${offer.name}."
            }

            "encounter" -> {
                createEncounter(state)
                message = "Wild Pokémon appeared!"
            }

            "startBattle" -> {
                if (state.battle != null || state.pendingCapturedPokemon != null ||
                    roster.size > maximumPokemonCount
                ) {
                    fail("Cannot start battle")
                }
                if (active.moves.none { it.supported != false && it.pp > 0 } &&
                    active.moves.any { it.pp > 0 }
                ) {
                    fail("Choose a Pokémon with a supported technique")
                }
                val wild = state.pendingEncounter?.pokemon?.takeIf { it.serverStats != null } ?: fail("No server encounter")
                state.battle =
                    SaveBattle(
                        wild = wild,
                        log = "Wild Pokémon appeared!",
                        rulesVersion = battleCatalog.active().version,
                        opponentPolicy = OpponentMovePolicy.EXPECTED_DAMAGE,
                    )
                state.pendingEncounter = null
                if (state.activitySyncVersion > 0) {
                    state.battleControlDeviceId = deviceId?.toString()
                    state.battleControlGeneration = Math.addExact(state.battleControlGeneration, 1L)
                }
            }

            "capture" -> {
                if (state.pendingCapturedPokemon != null) fail("Resolve roster capacity first")
                val battle = state.battle ?: fail("No battle")
                val wild = battle.wild
                val metadata = wild.serverStats ?: fail("No living server encounter")
                if (wild.hp <= 0) fail("No living server encounter")
                val ball =
                    catalog
                        .get(metadata.catalogVersion)
                        .rules.balls
                        .firstOrNull { it.id == request.item } ?: fail("Unknown ball")
                val count = stacks[ball.id] ?: 0
                if (count <= 0) fail("No ball in inventory")
                stacks[ball.id] = count - 1
                val threshold =
                    PokemonStats.captureThreshold(
                        wild.hp,
                        metadata.values[0],
                        metadata.captureRate,
                        ball.multiplierTenths,
                        wild.status ?: "null",
                    )
                var shakes = 0
                while (shakes < 4 && random.nextInt(65536) < threshold) shakes++
                visualEvents.add(
                    BattleVisualEvent(
                        "capture",
                        "opponent",
                        wild.hp,
                        wild.hp,
                        wild.maximumHP(),
                        move = ball.id,
                        shakes = shakes,
                        caught = shakes == 4,
                    ),
                )
                battle.captureAttempts++
                if (shakes == 4) {
                    if (metadata.dexNumber !in state.caughtSpecies) state.caughtSpecies.add(metadata.dexNumber)
                    wild.hp = metadata.values[0]
                    if (roster.size < maximumPokemonCount) roster.add(wild) else state.pendingCapturedPokemon = wild
                    state.battle = null
                    state.lastResolvedAt = now()
                    message = "Caught Pokémon with ${ball.name}!"
                } else {
                    battle.log = "${ball.name} shook $shakes times. Pokémon broke free!"
                }
            }

            "strike" -> {
                val slot = request.item?.toIntOrNull() ?: fail("Choose a move slot")
                visualEvents.addAll(if (state.battle?.gym != null) gyms.strike(state, slot, random) else turns.turn(state, slot, random))
            }

            "runAway" -> {
                if (state.battle != null && state.activitySyncVersion == 0) fail("Finish the battle first")
                state.battle = null
                state.pendingEncounter = null
                state.lastResolvedAt = now()
            }

            "useItem" -> {
                val offer = rules.items.firstOrNull { it.id == request.item } ?: fail("Unknown item")
                val count = stacks[offer.id] ?: 0
                if (count <= 0) fail("No item in inventory")
                val target =
                    if (request.pokemonId == null) {
                        active
                    } else {
                        roster.firstOrNull {
                            it.id.equals(request.pokemonId.toString(), true)
                        } ?: fail("Pokémon not owned")
                    }
                RecoveryItemPolicy.reason(offer, target, count, state.battle != null, request.moveSlot)?.let { fail(it) }
                val hpBefore = target.hp
                val maxHP = target.maximumHP()
                when {
                    offer.healingHP > 0 -> {
                        if (target.hp >= maxHP) fail("HP is already full")
                        target.hp = (target.hp + offer.healingHP).coerceAtMost(maxHP)
                    }

                    offer.curesStatus.isNotEmpty() -> {
                        if (target.status == null ||
                            (offer.curesStatus != "all" && target.status != offer.curesStatus)
                        ) {
                            fail("Item has no effect")
                        }
                        target.status = null
                    }

                    offer.ppRestore > 0 || offer.ppUp -> {
                        val move =
                            (
                                request.moveSlot?.let { target.moves.getOrNull(it) }
                                    ?: if (request.moveSlot == null && !offer.ppUp) target.moves.firstOrNull { it.pp < it.maxPP } else null
                            )
                                ?: fail("No move requires PP recovery")
                        if (offer.ppUp) {
                            if (move.ppUps >= 3) fail("Maximum PP Ups reached")
                            val base = move.basePP ?: move.maxPP
                            val maximum = base + base / 5 * (move.ppUps + 1)
                            move.basePP = base
                            move.ppUps++
                            move.pp += maximum - move.maxPP
                            move.maxPP = maximum
                        } else {
                            if (move.pp >= move.maxPP) fail("PP is already full")
                            move.pp = (move.pp + offer.ppRestore).coerceAtMost(move.maxPP)
                        }
                    }

                    else -> {
                        fail("Item has no effect")
                    }
                }
                stacks[offer.id] = count - 1
                if (state.battle != null &&
                    target.id == active.id
                ) {
                    visualEvents.add(BattleVisualEvent("recovery", "player", hpBefore, target.hp, maxHP, offer.name))
                }
                message = "Used ${offer.name}."
            }

            "rest" -> {
                if (state.battle != null) fail("Cannot rest during battle")
                val now = now()
                if (state.lastFreeRestAt?.let { now - it < rules.cooldownSeconds } == true) fail("Rest cooldown")
                active.hp = active.maximumHP()
                active.moves.forEach { it.pp = it.maxPP }
                state.lastFreeRestAt = now
            }

            "release" -> {
                if (state.battle != null) fail("Cannot release during battle")
                val captured = state.pendingCapturedPokemon
                val target = request.pokemonId?.toString() ?: fail("Choose a Pokémon")
                if (captured == null) {
                    if (roster.size <= maximumPokemonCount ||
                        !roster.removeIf { it.id.equals(target, true) }
                    ) {
                        fail("No excess owned Pokémon")
                    }
                    if (state.activeID.equals(target, true)) state.activeID = roster.first().id
                } else if (!captured.id.equals(target, true)) {
                    if (!roster.removeIf { it.id.equals(target, true) }) fail("Pokémon not owned")
                    roster.add(captured)
                    if (state.activeID.equals(target, true)) state.activeID = captured.id
                }
                state.pendingCapturedPokemon = null
            }

            else -> {
                fail("Unsupported command")
            }
        }
        if (request.action in setOf("capture", "useItem") && state.battle != null) {
            visualEvents.addAll(turns.turn(state, null, random))
            if (state.battle?.gym != null) gyms.afterTurn(state, visualEvents)
            if (state.battle == null) message = ""
        }
        state.inventory.stacks = stacks.filterValues { it > 0 }.toMutableMap()
        state.serverAuthority = true
        if (GymProgressPolicy.tier(state) > previousGymTier && GymProgressPolicy.tier(state) in 7..8) {
            state.legendaryEncounterCount = 0
        }
        if (message.isNotEmpty()) state.message = message
        if (state.activitySyncVersion > 0) {
            val blocked = state.pendingEncounter != null || state.battle != null || state.pendingCapturedPokemon != null
            if (!blocked && state.encounterEpochId == null) state.encounterEpochId = UUID.randomUUID().toString()
            if (state.battle == null) state.battleControlDeviceId = null
        }
        policy.normalizeEncounterProgress(state)
        val saved = saves.save(owner, current.version + 1, current.schemaVersion, state)
        val result =
            if (visualOpponent != null && visualEvents.isNotEmpty()) {
                saved.copy(
                    presentation =
                        BattlePresentation(
                            request.commandId,
                            visualPlayer,
                            visualOpponent,
                            visualEvents,
                            visualWeather,
                            visualGymId,
                        ),
                )
            } else {
                saved
            }
        receipts.save(
            GameCommandReceipt(ownerId = owner, commandId = request.commandId, request = signature, response = codec.serialize(result)),
        )
        events.publishEvent(GameSaveChanged(UUID.randomUUID(), owner, saved.version, saved.updatedAt))
        return result
    }
}
