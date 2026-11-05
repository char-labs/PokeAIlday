package com.pokeailday.matchmaking.domain
import java.time.Instant
import java.util.UUID

interface BattleInvitationRepository {
    fun find(id: UUID): BattleInvitation?

    fun list(owner: UUID): List<BattleInvitation>

    fun sentSince(
        owner: UUID,
        since: Instant,
    ): Int

    fun pendingSent(
        owner: UUID,
        now: Instant,
    ): Int

    fun activePair(
        first: UUID,
        second: UUID,
        now: Instant,
    ): Boolean

    fun save(invitation: BattleInvitation)

    fun deleteAccount(owner: UUID)
}
