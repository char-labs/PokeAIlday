package com.pokeailday.gamesync.application

import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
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
        repository.lock(userId)
        val current = repository.find(userId, lock = true)
        policy.validateSave(request.state, current?.state)
        val actualVersion = current?.version ?: 0L
        if (actualVersion != request.expectedVersion) {
            return GameSaveWriteResult.Conflict(
                current ?: GameSaveResponse(0, CURRENT_SCHEMA_VERSION, GameSaveState(), Instant.EPOCH),
            )
        }
        val saved = repository.save(userId, actualVersion + 1, request.schemaVersion, request.state)
        events.publishEvent(GameSaveChanged(UUID.randomUUID(), userId, saved.version, saved.updatedAt))
        return GameSaveWriteResult.Saved(saved)
    }

    companion object {
        const val CURRENT_SCHEMA_VERSION = 1
        const val MAX_SAVE_BYTES = 256 * 1024
    }
}
