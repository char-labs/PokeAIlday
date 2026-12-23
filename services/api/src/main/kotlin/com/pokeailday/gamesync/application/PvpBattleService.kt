package com.pokeailday.gamesync.application

import com.pokeailday.battle.api.BattleAbilities
import com.pokeailday.battle.api.CombatantState
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.PvpBattleStarter
import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.gamesync.api.request.PvpActionRequest
import com.pokeailday.gamesync.api.response.PvpBattleResponse
import com.pokeailday.gamesync.api.response.PvpInventoryResponse
import com.pokeailday.gamesync.api.response.PvpParticipantResponse
import com.pokeailday.gamesync.domain.pvp.PvpCommand
import com.pokeailday.gamesync.domain.pvp.PvpMatch
import com.pokeailday.gamesync.domain.pvp.PvpParticipant
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import com.pokeailday.gamesync.infrastructure.pvp.PvpRepository
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import com.pokeailday.identity.AccountDeleting
import org.slf4j.LoggerFactory
import org.springframework.context.ApplicationEventPublisher
import org.springframework.context.event.EventListener
import org.springframework.core.Ordered
import org.springframework.core.annotation.Order
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.transaction.PlatformTransactionManager
import org.springframework.transaction.annotation.Transactional
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.server.ResponseStatusException
import java.security.MessageDigest
import java.security.SecureRandom
import java.time.Instant
import java.util.HexFormat
import java.util.UUID

@Service
class PvpBattleService(
    private val matches: PvpRepository,
    private val saves: GameSaveRepository,
    private val codec: GameSnapshotCodec,
    private val catalog: BattleCatalog,
    private val items: WildCatalog,
    private val cloud: CloudRoster,
    private val resolver: PvpTurnResolver,
    private val learning: MoveLearningService,
    private val events: ApplicationEventPublisher,
    transactionManager: PlatformTransactionManager,
) : PvpBattleStarter {
    private val transactions = TransactionTemplate(transactionManager)
    private val log = LoggerFactory.getLogger(javaClass)

    @Transactional
    override fun start(
        id: UUID,
        first: UUID,
        second: UUID,
    ): UUID {
        require(first != second)
        val owners = listOf(first, second).sorted()
        owners.forEach(saves::lock)
        matches.find(id)?.let {
            check(it.participants.map { p -> p.owner }.toSet() == owners.toSet())
            return it.id
        }
        owners.forEach(matches::requireAvailable)
        val casual = owners.any(cloud::connected)
        val rules = if (casual) catalog.get(BattleCatalog.CLOUD_VERSION) else catalog.active()
        val participants =
            listOf(first, second).map { owner ->
                val pokemon =
                    if (casual) {
                        cloud.lead(owner, rules)
                    } else {
                        val save = saves.find(owner, lock = true) ?: fail("PVP_SAVE_REQUIRED")
                        val state = codec.copy(save.state)
                        if (state.battle != null || state.pendingEncounter != null || state.pendingCapturedPokemon != null) fail("PVP_BUSY")
                        learning.reconcile(state)
                        state.activePokemon() ?: fail("PVP_STARTER_REQUIRED")
                    }
                val stats = pokemon.serverStats ?: fail("PVP_SERVER_POKEMON_REQUIRED")
                if (pokemon.hp <= 0 || pokemon.moves.isEmpty()) fail("PVP_RECOVERY_REQUIRED")
                if (pokemon.moves.any { it.pp > 0 } && pokemon.moves.none { it.pp > 0 && it.supported != false }) fail("PVP_MOVE_REQUIRED")
                PvpParticipant(
                    owner,
                    codec.copy(pokemon),
                    codec.copy(pokemon),
                    CombatantState(
                        owner.toString(),
                        pokemon.progression.profile.speciesName,
                        pokemon.level(),
                        stats.values.toList(),
                        rules.rules.species(stats.dexNumber).types,
                        pokemon.hp,
                        pokemon.status,
                        ability = BattleAbilities.resolve(pokemon.ability?.abilityId, rules.rules),
                    ),
                )
            }
        val seed = HexFormat.of().formatHex(ByteArray(32).also { SecureRandom().nextBytes(it) })
        val commitment = "$id:$seed:${rules.version}:pvp-v1"
        val commit = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(commitment.toByteArray(Charsets.UTF_8)))
        matches.save(
            PvpMatch(
                id,
                participants,
                seed,
                commit,
                rules.version,
                items.active().version,
                deadline = Instant.now().plusSeconds(60),
                casual = casual,
            ),
        )
        return id
    }

    fun latest(owner: UUID): PvpBattleResponse? {
        val match = matches.latest(owner) ?: return null
        settle(match.id)
        return view(matches.find(match.id)!!, owner)
    }

    fun get(
        owner: UUID,
        id: UUID,
        after: Int? = null,
    ): PvpBattleResponse {
        if (after != null && after < 0) fail("PVP_INVALID_CURSOR", HttpStatus.BAD_REQUEST)
        val match = owned(owner, id)
        settle(match.id)
        return view(owned(owner, id), owner, after)
    }

    fun submit(
        owner: UUID,
        id: UUID,
        request: PvpActionRequest,
    ): PvpBattleResponse {
        // Persist the accepted choice before resolution so a crash cannot lose a submitted turn.
        transactions.executeWithoutResult {
            val match = locked(owner, id)
            match.commands.firstOrNull { it.request.commandId == request.commandId }?.let {
                if (it.owner != owner || it.request != request) fail("PVP_COMMAND_CONFLICT")
                return@executeWithoutResult
            }
            if (match.status != "ACTIVE" || match.failureCode != null) fail("PVP_NOT_ACTIVE")
            if (request.turn != match.turn || !Instant.now().isBefore(match.deadline)) fail("PVP_STALE_TURN")
            if (match.choices().any { it.owner == owner }) fail("PVP_ALREADY_SUBMITTED")
            if (match.casual && request.kind == "ITEM") fail("PVP_CASUAL_NO_ITEMS")
            val stock =
                if (match.casual) {
                    emptyMap()
                } else {
                    saves
                        .find(owner, lock = true)
                        ?.state
                        ?.inventory
                        ?.stacks
                        ?: fail("PVP_SAVE_REQUIRED")
                }
            resolver.validate(match, owner, request, stock)
            match.commands.add(PvpCommand(owner, request))
            match.version++
            matches.save(match)
        }
        settle(id)
        return view(owned(owner, id), owner)
    }

    fun recoverPending() {
        for (id in matches.activeIds()) {
            try {
                settle(id)
            } catch (failure: RuntimeException) {
                log.error(
                    "pvp_recovery_pending battleId={} errorCode={} stack={}",
                    id,
                    failure.javaClass.simpleName,
                    failure.stackTrace.joinToString("\n"),
                )
            }
        }
    }

    fun settle(id: UUID) {
        val observed = matches.find(id) ?: return
        if (observed.status != "ACTIVE") return
        if (observed.failureCode != null) {
            compensate(id)
            return
        }
        if (!observed.ready(Instant.now()) && observed.choices().none { it.request.kind == "FORFEIT" }) return
        val expectedTurn = observed.turn
        val expectedVersion = observed.version
        try {
            transactions.executeWithoutResult {
                val match = locked(observed.participants[0].owner, id)
                if (match.status != "ACTIVE" || match.turn != expectedTurn || match.version != expectedVersion) return@executeWithoutResult
                if (match.failureCode != null) return@executeWithoutResult
                val before = match.participants.associate { it.owner to it.consumed.toMap() }
                resolver.resolve(match, Instant.now())
                persistParticipants(match, before, restore = false)
                match.version++
                matches.save(match)
            }
        } catch (failure: RuntimeException) {
            log.error(
                "pvp_resolution_failed battleId={} turn={} version={} commandIds={} errorCode={} stack={}",
                id,
                expectedTurn,
                expectedVersion,
                observed.choices().map { it.request.commandId },
                failure.javaClass.simpleName,
                failure.stackTrace.joinToString("\n"),
            )
            // A lost commit acknowledgement is not evidence of rollback. Re-read under locks first.
            try {
                transactions.executeWithoutResult {
                    val match = locked(observed.participants[0].owner, id)
                    if (match.status != "ACTIVE" || match.turn != expectedTurn ||
                        match.version != expectedVersion
                    ) {
                        return@executeWithoutResult
                    }
                    match.failureCode = "RESOLUTION_FAILED"
                    matches.failure(id, expectedTurn, failure.javaClass.simpleName)
                    matches.save(match)
                }
                compensate(id)
            } catch (recoveryFailure: RuntimeException) {
                // The durable accepted choices remain discoverable after DB recovery.
                log.error(
                    "pvp_recovery_pending battleId={} turn={} errorCode={} stack={}",
                    id,
                    expectedTurn,
                    recoveryFailure.javaClass.simpleName,
                    recoveryFailure.stackTrace.joinToString("\n"),
                )
                throw ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "PVP_RECOVERY_PENDING")
            }
        }
    }

    private fun compensate(id: UUID) {
        transactions.executeWithoutResult {
            val observed = matches.find(id) ?: return@executeWithoutResult
            val match = locked(observed.participants[0].owner, id)
            if (match.status != "ACTIVE" || match.failureCode == null) return@executeWithoutResult
            persistParticipants(match, emptyMap(), restore = true)
            match.status = "VOID"
            match.winner = null
            match.version++
            matches.save(match)
        }
    }

    private fun persistParticipants(
        match: PvpMatch,
        before: Map<UUID, Map<String, Int>>,
        restore: Boolean,
        skipOwner: UUID? = null,
    ) {
        if (match.casual) return
        for (p in match.participants) {
            if (p.owner == skipOwner) continue
            val current = saves.find(p.owner, lock = true) ?: error("PVP_SAVE_MISSING")
            val state = codec.copy(current.state)
            val index = state.pokemon.indexOfFirst { it.id == p.original.id }
            check(index >= 0) { "PVP_POKEMON_MISSING" }
            val target = state.pokemon[index]
            val source = if (restore) p.original else p.pokemon
            // Restore only the combat-owned fields, never replace unrelated progression or inventory.
            target.hp = source.hp
            target.status = source.status
            target.moves = codec.copy(source).moves
            target.ability = codec.copy(source).ability
            for ((item, total) in p.consumed) {
                val count = state.inventory.stacks[item] ?: 0
                val delta = if (restore) total else -(total - (before[p.owner]?.get(item) ?: 0))
                val next = Math.addExact(count, delta)
                check(next >= 0) { "PVP_INVENTORY_MISSING" }
                state.inventory.stacks[item] = next
            }
            if (restore) {
                p.pokemon.hp = p.original.hp
                p.pokemon.status = p.original.status
                p.pokemon.moves = codec.copy(p.original).moves
            }
            val saved = saves.save(p.owner, current.version + 1, current.schemaVersion, state)
            events.publishEvent(GameSaveChanged(UUID.randomUUID(), p.owner, saved.version, saved.updatedAt))
        }
    }

    private fun locked(
        owner: UUID,
        id: UUID,
    ): PvpMatch {
        val observed = owned(owner, id)
        observed.participants
            .map { it.owner }
            .sorted()
            .forEach(saves::lock)
        return matches.find(id, lock = true) ?: fail("PVP_NOT_FOUND", HttpStatus.NOT_FOUND)
    }

    private fun owned(
        owner: UUID,
        id: UUID,
    ): PvpMatch {
        val match = matches.find(id) ?: fail("PVP_NOT_FOUND", HttpStatus.NOT_FOUND)
        if (match.participants.none { it.owner == owner }) fail("PVP_NOT_FOUND", HttpStatus.NOT_FOUND)
        return match
    }

    private fun view(
        match: PvpMatch,
        owner: UUID,
        after: Int? = null,
    ): PvpBattleResponse {
        check(match.participants.any { it.owner == owner })
        return PvpBattleResponse(
            match.id,
            match.turn,
            match.version,
            match.status,
            match.deadline,
            match.winner,
            match.seedCommit,
            match.failureCode,
            match.participants.map {
                PvpParticipantResponse(
                    it.owner,
                    it.pokemon,
                    match.choices().any { choice ->
                        choice.owner == it.owner
                    },
                )
            },
            match.events.drop(after ?: maxOf(0, match.events.size - 200)).take(200),
            minOf(match.events.size.toLong(), (after ?: maxOf(0, match.events.size - 200)).toLong() + 200L).toInt(),
            PvpInventoryResponse(
                if (match.casual) {
                    emptyMap()
                } else {
                    saves
                        .find(owner)
                        ?.state
                        ?.inventory
                        ?.stacks
                        ?.toMap() ?: fail("PVP_SAVE_REQUIRED")
                },
            ),
            match.seed.takeIf { match.status != "ACTIVE" },
        )
    }

    @EventListener
    @Order(Ordered.HIGHEST_PRECEDENCE)
    fun deleteAccount(event: AccountDeleting) {
        val active = matches.latest(event.userId)
        if (active?.status == "ACTIVE") {
            val match = locked(event.userId, active.id)
            if (match.status == "ACTIVE") {
                match.failureCode = "ACCOUNT_DELETED"
                persistParticipants(match, emptyMap(), restore = true, skipOwner = event.userId)
                match.status = "VOID"
                match.winner = null
                match.version++
                matches.save(match)
            }
        }
        matches.deleteOwner(event.userId)
    }

    private fun fail(
        code: String,
        status: HttpStatus = HttpStatus.CONFLICT,
    ): Nothing = throw ResponseStatusException(status, code)
}
