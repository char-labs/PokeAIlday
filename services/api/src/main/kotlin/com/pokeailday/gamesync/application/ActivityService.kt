package com.pokeailday.gamesync.application

import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.gamesync.api.request.ActivityBatchRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.domain.activity.ActivityRangeConflict
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.infrastructure.ActivityRangeRepository
import com.pokeailday.gamesync.infrastructure.DesktopActivityRepository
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
import java.time.Instant
import java.util.UUID

@Service
class ActivityService(
    private val saves: GameSaveRepository,
    private val ranges: ActivityRangeRepository,
    private val receipts: GameCommandReceiptStore,
    private val codec: GameSnapshotCodec,
    private val growth: ActivityGrowthService,
    private val encounters: EncounterActivityService,
    private val events: ApplicationEventPublisher,
    private val pvp: PvpRepository,
    private val abilities: PokemonAbilityService,
    private val desktop: DesktopActivityRepository,
) {
    @Transactional
    fun activate(owner: UUID): GameSaveResponse {
        saves.lock(owner)
        val current = saves.find(owner, lock = true) ?: fail("Create a game save first")
        pvp.requireAvailable(owner)
        if (current.state.activitySyncVersion == 1) return current
        if (current.state.activePokemon() == null) fail("Choose a starter before activating activity synchronization")
        val state = codec.copy(current.state)
        abilities.reconcile(state)
        state.activitySyncVersion = 1
        state.serverAuthority = true
        state.processedTokens = 0
        state.pokemon.forEach { it.progression.processedTokenCount = 0 }
        state.activityRemainder = state.activePokemon()?.progression?.remainingTokens ?: 0
        state.encounterXP = 0
        state.encounterProgressRemainder = 0
        state.encounterEpochId = if (blocked(state)) null else UUID.randomUUID().toString()
        state.encounterNotificationClaimed = false
        val saved = saves.save(owner, current.version + 1, current.schemaVersion, state)
        events.publishEvent(GameSaveChanged(UUID.randomUUID(), owner, saved.version, saved.updatedAt))
        return saved
    }

    @Transactional
    fun submit(
        owner: UUID,
        request: ActivityBatchRequest,
    ): GameSaveResponse {
        if (request.activities.size !in 1..100) badRequest("An activity batch must contain 1 to 100 ranges")
        request.epochId?.let {
            try {
                UUID.fromString(it)
            } catch (failure: IllegalArgumentException) {
                throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid encounter epoch", failure)
            }
        }
        for (activity in request.activities) {
            if (!activity.sourceKey.matches(Regex("[0-9a-f]{64}")) || activity.startCredit < 0 ||
                activity.endCredit <= activity.startCredit || activity.endCredit > Long.MAX_VALUE / 100 ||
                activity.endCredit - activity.startCredit > 1000000
            ) {
                badRequest("Invalid activity range")
            }
        }
        saves.lock(owner)
        val signature = "activity:" + codec.serialize(request)
        receipts.find(owner, request.batchId)?.let {
            if (it.first != signature) badRequest("Batch ID reused with different arguments")
            return codec.response(it.second)
        }
        val current = saves.find(owner, lock = true) ?: fail("Create a game save first")
        if (current.state.activitySyncVersion != 1) fail("Activate activity synchronization first")
        pvp.requireAvailable(owner)
        val state = codec.copy(current.state)
        abilities.reconcile(state)
        var credits = 0L
        try {
            for (activity in request.activities) credits = Math.addExact(credits, ranges.append(owner, activity))
        } catch (failure: ActivityRangeConflict) {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST, failure.message, failure)
        }
        if (credits > 0) desktop.recordCli(owner, Instant.now())
        growth.apply(state, credits)
        encounters.apply(state, credits = credits, epoch = request.epochId)
        val saved = saves.save(owner, current.version + 1, current.schemaVersion, state)
        receipts.save(
            GameCommandReceipt(
                ownerId = owner,
                commandId = request.batchId,
                request = signature,
                response = codec.serialize(saved),
            ),
        )
        events.publishEvent(GameSaveChanged(UUID.randomUUID(), owner, saved.version, saved.updatedAt))
        return saved
    }

    private fun blocked(state: GameSaveState): Boolean =
        state.pendingEncounter != null || state.battle != null || state.pendingCapturedPokemon != null

    private fun fail(reason: String): Nothing = throw ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, reason)

    private fun badRequest(reason: String): Nothing = throw ResponseStatusException(HttpStatus.BAD_REQUEST, reason)
}
