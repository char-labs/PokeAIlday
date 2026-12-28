package com.pokeailday.gamesync.application

import com.pokeailday.gamesync.api.request.CloudSaveRequest
import com.pokeailday.gamesync.api.request.DashboardRequest
import com.pokeailday.gamesync.api.response.CloudAccountResponse
import com.pokeailday.gamesync.api.response.CloudSaveResponse
import com.pokeailday.gamesync.api.response.DashboardResponse
import com.pokeailday.gamesync.infrastructure.CloudSaveRepository
import com.pokeailday.gamesync.infrastructure.serialization.CloudSaveValidator
import com.pokeailday.identity.AccountDirectory
import org.springframework.context.ApplicationEventPublisher
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import org.springframework.web.server.ResponseStatusException
import java.util.UUID

@Service
class CloudProfileService(
    private val repository: CloudSaveRepository,
    private val accounts: AccountDirectory,
    private val validator: CloudSaveValidator,
    private val events: ApplicationEventPublisher,
) {
    fun account(owner: UUID): CloudAccountResponse {
        val profile = accounts.profiles(setOf(owner))[owner] ?: throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
        return CloudAccountResponse(owner, profile.githubLogin, profile.providers)
    }

    fun read(
        owner: UUID,
        version: Long?,
    ): CloudSaveResponse = repository.read(owner, version) ?: throw ResponseStatusException(HttpStatus.NOT_FOUND)

    @Transactional
    fun put(
        owner: UUID,
        request: CloudSaveRequest,
    ): CloudWriteResult {
        validator.validate(request)
        lock(owner)
        val current = repository.latest(owner)
        val version = current?.version ?: 0L
        if (request.expectedVersion != version) {
            // A retry after a lost response can acknowledge the exact commit, never replace a newer one.
            if (current != null && request.expectedVersion == version - 1 && current.state == request.state) {
                return CloudWriteResult.Saved(current)
            }
            return CloudWriteResult.Conflict(current)
        }
        if (current != null && current.state == request.state) return CloudWriteResult.Saved(current)
        events.publishEvent(CloudSaveChanging(owner, request.state))
        return CloudWriteResult.Saved(repository.append(owner, version + 1, request.state))
    }

    fun history(owner: UUID) = repository.history(owner)

    fun dashboard(owner: UUID) = repository.dashboard(owner)

    @Transactional
    fun updateDashboard(
        owner: UUID,
        request: DashboardRequest,
    ): DashboardResponse {
        if (request.template !in setOf("classic", "compact", "trainer") || request.alignment !in setOf("left", "center", "right")) {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST)
        }
        lock(owner)
        val settings = DashboardResponse(request.template, request.alignment)
        repository.updateDashboard(owner, settings)
        return settings
    }

    private fun lock(owner: UUID) {
        if (!accounts.lockExistingAccount(owner)) throw ResponseStatusException(HttpStatus.UNAUTHORIZED)
    }
}
