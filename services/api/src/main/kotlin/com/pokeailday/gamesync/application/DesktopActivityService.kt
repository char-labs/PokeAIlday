package com.pokeailday.gamesync.application
import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.gamesync.api.request.DesktopActivityRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.configuration.DesktopActivityProperties
import com.pokeailday.gamesync.domain.activity.DesktopActivityPolicy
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
class DesktopActivityService(
    private val saves: GameSaveRepository,
    private val records: DesktopActivityRepository,
    private val receipts: GameCommandReceiptStore,
    private val codec: GameSnapshotCodec,
    private val growth: ActivityGrowthService,
    private val properties: DesktopActivityProperties,
    private val events: ApplicationEventPublisher,
    private val pvp: PvpRepository,
    private val encounters: EncounterActivityService,
) {
    @Transactional
    fun submit(
        owner: UUID,
        device: UUID,
        request: DesktopActivityRequest,
    ): GameSaveResponse {
        if (request.provider !in setOf("claude-desktop", "chatgpt") || request.activeSeconds !in 0..30) {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid desktop activity")
        }
        request.epochId?.let {
            try {
                UUID.fromString(it)
            } catch (failure: IllegalArgumentException) {
                throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid encounter epoch", failure)
            }
        }
        saves.lock(owner)
        val signature = "desktop:$device:" + codec.serialize(request)
        receipts.find(owner, request.eventId)?.let {
            if (it.first != signature) throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Event ID reused")
            return codec.response(it.second)
        }
        val current =
            saves.find(owner, lock = true)
                ?: throw ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, "Create a game save first")
        if (current.state.activitySyncVersion != 1 || current.state.activePokemon() == null) {
            throw ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, "Activate activity synchronization first")
        }
        pvp.requireAvailable(owner)
        val decision =
            DesktopActivityPolicy.observe(
                records.find(owner),
                Instant.now(),
                device,
                if (current.state.battle == null) request.activeSeconds else 0,
                properties.secondsPerXp,
                properties.dailyXpLimit,
                properties.cliCooldownSeconds,
            )
        records.save(owner, decision.state)
        val state = codec.copy(current.state)
        growth.applyDirectXp(state, decision.awardedXp)
        encounters.apply(state, seconds = decision.acceptedSeconds, epoch = request.epochId)
        val saved =
            if (state != current.state) {
                saves.save(owner, current.version + 1, current.schemaVersion, state).also {
                    events.publishEvent(GameSaveChanged(UUID.randomUUID(), owner, it.version, it.updatedAt))
                }
            } else {
                current
            }
        receipts.save(
            GameCommandReceipt(
                ownerId = owner,
                commandId = request.eventId,
                request = signature,
                response = codec.serialize(saved),
            ),
        )
        return saved
    }
}
