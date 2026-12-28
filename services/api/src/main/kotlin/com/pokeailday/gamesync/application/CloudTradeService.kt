package com.pokeailday.gamesync.application

import com.pokeailday.gamesync.api.request.CloudSaveRequest
import com.pokeailday.gamesync.api.request.CloudTradeRequest
import com.pokeailday.gamesync.api.response.CloudSaveResponse
import com.pokeailday.gamesync.api.response.CloudTradeResponse
import com.pokeailday.gamesync.domain.snapshot.CloudMember
import com.pokeailday.gamesync.infrastructure.CloudSaveRepository
import com.pokeailday.gamesync.infrastructure.CloudTradeRepository
import com.pokeailday.gamesync.infrastructure.serialization.CloudSaveValidator
import com.pokeailday.identity.AccountDirectory
import org.springframework.context.event.EventListener
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import org.springframework.web.server.ResponseStatusException
import java.time.Instant
import java.util.UUID

@Service
class CloudTradeService(
    private val trades: CloudTradeRepository,
    private val saves: CloudSaveRepository,
    private val validator: CloudSaveValidator,
    private val accounts: AccountDirectory,
    private val exchange: CloudExchange,
) {
    @EventListener
    fun checkOwnership(change: CloudSaveChanging) {
        val state = change.state
        val ids = state.pokemon.mapTo(mutableSetOf()) { UUID.fromString(it.id) }
        state.storage?.boxes?.forEach { box -> box.slots.filterNotNull().forEach { ids.add(UUID.fromString(it.id)) } }
        state.pendingCapturedPokemon?.let { ids.add(UUID.fromString(it.id)) }
        trades.checkOwnership(change.userId, ids)
    }

    fun list(user: UUID) = trades.list(user).map(::view)

    fun get(
        user: UUID,
        id: UUID,
    ) = view(owned(user, id))

    private fun owned(
        user: UUID,
        id: UUID,
    ) = trades.find(id)?.takeIf { user == it.sender || user == it.recipient } ?: missing()

    private fun view(t: CloudTradeResponse): CloudTradeResponse {
        if (t.status !in setOf("OFFERED", "ACCEPTED")) return t
        if (!Instant.now().isBefore(t.expiresAt)) return t.copy(status = "EXPIRED")
        val first = saves.latest(t.sender)
        val second = t.secondId?.let { saves.latest(t.recipient) }
        if (first?.version != t.firstVersion || second?.version != t.secondVersion) return t.copy(status = "STALE")
        return t.copy(
            firstPet = exchange.pet(first.state, t.firstId),
            secondPet =
                second?.let {
                    exchange.pet(it.state, requireNotNull(t.secondId))
                },
        )
    }

    @Transactional
    fun update(
        user: UUID,
        id: UUID,
        request: CloudTradeRequest,
    ): CloudTradeResponse {
        if (request.action == "OFFER") return offer(user, id, request)
        val original = owned(user, id)
        accounts.lockAccounts(setOf(original.sender, original.recipient))
        val t = owned(user, id)
        val current = view(t)
        if (current.status !in setOf("OFFERED", "ACCEPTED")) return current
        val next =
            when (request.action) {
                "CANCEL" -> {
                    t.copy(status = "CANCELLED")
                }

                "ACCEPT" -> {
                    if (user != t.recipient) missing()
                    if (t.status == "ACCEPTED") {
                        if (t.secondId != request.pokemon || t.secondVersion != request.version) conflict()
                        return current
                    }
                    val pet = select(user, request)
                    if (pet == t.firstId) conflict()
                    t.copy(status = "ACCEPTED", secondId = pet, secondVersion = request.version)
                }

                "CONFIRM" -> {
                    if (user != t.sender || t.status != "ACCEPTED") conflict()
                    val a = requireNotNull(current.firstPet)
                    val b = requireNotNull(current.secondPet)
                    if (Instant.now() >= t.expiresAt) conflict()
                    trades.transfer(t.firstId, t.sender, t.recipient)
                    trades.transfer(requireNotNull(t.secondId), t.recipient, t.sender)
                    apply(t.sender, saves.latest(t.sender) ?: conflict(), a, b)
                    apply(t.recipient, saves.latest(t.recipient) ?: conflict(), b, a)
                    t.copy(status = "COMPLETED")
                }

                else -> {
                    conflict()
                }
            }
        trades.save(next)
        return view(next)
    }

    private fun select(
        user: UUID,
        request: CloudTradeRequest,
    ): UUID {
        val save = saves.latest(user) ?: conflict()
        if (request.version != save.version) conflict()
        val id = request.pokemon ?: conflict()
        exchange.pet(save.state, id)
        trades.register(user, id)
        return id
    }

    private fun offer(
        user: UUID,
        id: UUID,
        request: CloudTradeRequest,
    ): CloudTradeResponse {
        val peer = request.peer?.takeIf { it != user } ?: conflict()
        val users = setOf(user, peer)
        accounts.lockAccounts(users)
        if (accounts.profiles(users).size != 2) missing()
        trades.find(id)?.let {
            if (it.sender != user || it.recipient != peer || it.firstId != request.pokemon || it.firstVersion != request.version) conflict()
            return view(it)
        }
        if (trades.recent(user) >= 10) throw ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS)
        val first = select(user, request)
        val result = CloudTradeResponse(id, user, peer, first, requireNotNull(request.version), Instant.now().plusSeconds(300))
        trades.save(result)
        return view(result)
    }

    private fun apply(
        user: UUID,
        save: CloudSaveResponse,
        outgoing: CloudMember,
        incoming: CloudMember,
    ) {
        val state = exchange.replace(save.state, outgoing, incoming)
        validator.validate(CloudSaveRequest(save.version, 1, state))
        checkOwnership(CloudSaveChanging(user, state))
        saves.append(user, save.version + 1, state)
    }

    private fun missing(): Nothing = throw ResponseStatusException(HttpStatus.NOT_FOUND)

    private fun conflict(): Nothing = throw ResponseStatusException(HttpStatus.CONFLICT, "TRADE_CONFLICT")
}
