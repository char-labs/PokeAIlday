package com.pokeailday.gamesync.application

import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import com.pokeailday.gamesync.infrastructure.pvp.PvpRepository
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import com.pokeailday.identity.AccountDirectory
import org.springframework.context.ApplicationEventPublisher
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import org.springframework.web.server.ResponseStatusException
import java.time.Instant
import java.util.UUID

@Service
class GameSaveApplicationService(
    private val repository: GameSaveRepository,
    private val codec: GameSnapshotCodec,
    private val policy: GamePolicyService,
    private val events: ApplicationEventPublisher,
    private val pvp: PvpRepository,
    private val abilities: PokemonAbilityService,
    private val accounts: AccountDirectory,
) {
    fun get(userId: UUID): GameSaveResponse? = repository.find(userId)

    @Transactional
    fun put(
        userId: UUID,
        request: SaveWriteRequest,
    ): GameSaveWriteResult {
        if (request.expectedVersion < 0 || request.schemaVersion != CURRENT_SCHEMA_VERSION ||
            codec.encode(request.state).toByteArray(Charsets.UTF_8).size > MAX_SAVE_BYTES
        ) {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid or unsupported game save")
        }

        try {
            codec.validate(request.state)
        } catch (failure: IllegalArgumentException) {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid game save", failure)
        }
        if (!accounts.lockExistingAccount(userId)) {
            throw ResponseStatusException(HttpStatus.UNAUTHORIZED, "Account no longer exists")
        }
        repository.lock(userId)
        pvp.requireAvailable(userId)
        val current = repository.find(userId, lock = true)
        if (current?.state?.activitySyncVersion == 1) return GameSaveWriteResult.Conflict(current)
        if (request.state.activitySyncVersion != 0 || request.state.encounterEpochId != null ||
            request.state.activityRemainder != 0L || request.state.battleControlDeviceId != null ||
            request.state.battleControlGeneration != 0L || request.state.encounterNotificationClaimed
        ) {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Activity metadata is managed by the server")
        }
        policy.validateSave(request.state, current?.state)
        val actualVersion = current?.version ?: 0L
        if (actualVersion != request.expectedVersion) {
            return GameSaveWriteResult.Conflict(
                current ?: GameSaveResponse(0, CURRENT_SCHEMA_VERSION, GameSaveState(), Instant.EPOCH),
            )
        }
        val state = codec.copy(request.state)
        abilities.reconcile(state)
        policy.normalizeEncounterProgress(state, current?.state)
        val saved = repository.save(userId, actualVersion + 1, request.schemaVersion, state)
        events.publishEvent(GameSaveChanged(UUID.randomUUID(), userId, saved.version, saved.updatedAt))
        return GameSaveWriteResult.Saved(saved)
    }

    companion object {
        const val CURRENT_SCHEMA_VERSION = 1
        const val MAX_SAVE_BYTES = 256 * 1024
    }
}
