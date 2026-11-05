package com.pokeailday.matchmaking.domain
import java.time.Instant
import java.util.UUID

data class BattleInvitation(
    val id: UUID,
    val senderId: UUID,
    val recipientId: UUID,
    val status: InvitationStatus,
    val createdAt: Instant,
    val expiresAt: Instant,
) {
    fun effectiveStatus(now: Instant): InvitationStatus =
        if (status == InvitationStatus.PENDING &&
            !expiresAt.isAfter(now)
        ) {
            InvitationStatus.EXPIRED
        } else {
            status
        }

    fun respond(
        actor: UUID,
        next: InvitationStatus,
        now: Instant,
    ): BattleInvitation {
        require(effectiveStatus(now) == InvitationStatus.PENDING) { "INVITATION_NOT_PENDING" }
        require(
            (next == InvitationStatus.CANCELLED && actor == senderId) ||
                (next in setOf(InvitationStatus.ACCEPTED, InvitationStatus.DECLINED) && actor == recipientId),
        ) { "INVITATION_FORBIDDEN" }
        return copy(status = next)
    }
}
