package com.pokeailday.gamesync.application

import com.pokeailday.gamesync.GameSaveResponse
import com.pokeailday.gamesync.SaveWriteRequest
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.ObjectMapper
import java.time.Instant
import java.util.UUID

sealed interface GameSaveWriteResult {
    data class Saved(val save: GameSaveResponse) : GameSaveWriteResult
    data class Conflict(val current: GameSaveResponse) : GameSaveWriteResult
}

@Service
class GameSaveApplicationService(
    private val repository: GameSaveRepository,
    private val mapper: ObjectMapper,
    private val policy: GamePolicyService,
) {
    fun get(userId: UUID): GameSaveResponse? = repository.find(userId)

    @Transactional
    fun put(userId: UUID, request: SaveWriteRequest): GameSaveWriteResult {
        if (request.expectedVersion < 0 || request.schemaVersion != CURRENT_SCHEMA_VERSION ||
            request.state.isNull || mapper.writeValueAsBytes(request.state).size > MAX_SAVE_BYTES
        ) throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid or unsupported game save")

        repository.lock(userId)
        val current = repository.find(userId, lock = true)
        policy.validateSave(request.state, current?.state)
        val actualVersion = current?.version ?: 0L
        if (actualVersion != request.expectedVersion) {
            return GameSaveWriteResult.Conflict(
                current ?: GameSaveResponse(0, CURRENT_SCHEMA_VERSION, mapper.createObjectNode(), Instant.EPOCH)
            )
        }
        return GameSaveWriteResult.Saved(repository.save(userId, actualVersion + 1, request.schemaVersion, request.state))
    }

    companion object {
        const val CURRENT_SCHEMA_VERSION = 1
        const val MAX_SAVE_BYTES = 256 * 1024
    }
}
