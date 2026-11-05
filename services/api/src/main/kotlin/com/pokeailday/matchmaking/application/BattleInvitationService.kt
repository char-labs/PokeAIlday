package com.pokeailday.matchmaking.application
import com.pokeailday.gamesync.PvpBattleStarter
import com.pokeailday.identity.AccountDirectory
import com.pokeailday.matchmaking.api.response.BattleInvitationResponse
import com.pokeailday.matchmaking.api.response.InvitationInboxResponse
import com.pokeailday.matchmaking.domain.BattleInvitation
import com.pokeailday.matchmaking.domain.BattleInvitationRepository
import com.pokeailday.matchmaking.domain.InvitationStatus
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import org.springframework.web.server.ResponseStatusException
import java.time.Instant
import java.util.UUID

@Service
class BattleInvitationService(
    private val repository: BattleInvitationRepository,
    private val accounts: AccountDirectory,
    private val battles: PvpBattleStarter,
) {
    @Transactional(readOnly = true)
    fun inbox(owner: UUID): InvitationInboxResponse {
        val invitations = repository.list(owner)
        val profiles = accounts.profiles(invitations.flatMap { listOf(it.senderId, it.recipientId) }.toSet())
        val now = Instant.now()
        return InvitationInboxResponse(owner, invitations.map { response(it, now, profiles.mapValues { p -> p.value.nickname }) })
    }

    @Transactional
    fun send(
        owner: UUID,
        recipient: UUID,
        requestId: UUID,
    ): BattleInvitationResponse {
        if (owner == recipient) fail(HttpStatus.BAD_REQUEST, "SELF_INVITATION")
        accounts.lockAccounts(setOf(owner, recipient))
        val profiles = accounts.profiles(setOf(owner, recipient)).mapValues { it.value.nickname }
        if (profiles.size != 2) fail(HttpStatus.NOT_FOUND, "ACCOUNT_NOT_FOUND")
        val now = Instant.now()
        repository.find(requestId)?.let {
            if (it.senderId != owner || it.recipientId != recipient) fail(HttpStatus.CONFLICT, "IDEMPOTENCY_CONFLICT")
            return response(it, now, profiles)
        }
        if (repository.sentSince(owner, now.minusSeconds(60)) >= 10 || repository.pendingSent(owner, now) >= 10) {
            fail(HttpStatus.TOO_MANY_REQUESTS, "INVITATION_LIMIT")
        }
        if (repository.activePair(owner, recipient, now)) fail(HttpStatus.CONFLICT, "INVITATION_ALREADY_PENDING")
        val invitation = BattleInvitation(requestId, owner, recipient, InvitationStatus.PENDING, now, now.plusSeconds(300))
        repository.save(invitation)
        return response(invitation, now, profiles)
    }

    @Transactional
    fun respond(
        owner: UUID,
        id: UUID,
        next: InvitationStatus,
    ): BattleInvitationResponse {
        val original = repository.find(id) ?: fail(HttpStatus.NOT_FOUND, "INVITATION_NOT_FOUND")
        if (owner != original.senderId && owner != original.recipientId) fail(HttpStatus.NOT_FOUND, "INVITATION_NOT_FOUND")
        accounts.lockAccounts(setOf(original.senderId, original.recipientId))
        val current = repository.find(id) ?: fail(HttpStatus.NOT_FOUND, "INVITATION_NOT_FOUND")
        if ((next == InvitationStatus.CANCELLED && owner != current.senderId) ||
            (next in setOf(InvitationStatus.ACCEPTED, InvitationStatus.DECLINED) && owner != current.recipientId)
        ) {
            fail(HttpStatus.FORBIDDEN, "INVITATION_FORBIDDEN")
        }
        if (next !in setOf(InvitationStatus.ACCEPTED, InvitationStatus.DECLINED, InvitationStatus.CANCELLED)) {
            fail(HttpStatus.BAD_REQUEST, "INVALID_INVITATION_ACTION")
        }
        val now = Instant.now()
        val updated =
            if (current.status == next) {
                current
            } else {
                try {
                    current.respond(owner, next, now)
                } catch (
                    _: IllegalArgumentException,
                ) {
                    fail(HttpStatus.CONFLICT, "INVITATION_NOT_PENDING")
                }
            }
        if (updated != current) repository.save(updated)
        if (updated.status == InvitationStatus.ACCEPTED) battles.start(updated.id, updated.senderId, updated.recipientId)
        return response(updated, now, accounts.profiles(setOf(current.senderId, current.recipientId)).mapValues { it.value.nickname })
    }

    private fun response(
        value: BattleInvitation,
        now: Instant,
        names: Map<UUID, String>,
    ) = BattleInvitationResponse(
        value.id,
        value.senderId,
        value.recipientId,
        names[value.senderId] ?: value.senderId.toString(),
        names[value.recipientId] ?: value.recipientId.toString(),
        value.effectiveStatus(now),
        value.createdAt,
        value.expiresAt,
    )

    private fun fail(
        status: HttpStatus,
        code: String,
    ): Nothing = throw ResponseStatusException(status, code)
}
