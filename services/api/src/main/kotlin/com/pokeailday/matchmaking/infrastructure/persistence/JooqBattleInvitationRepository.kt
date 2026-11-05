package com.pokeailday.matchmaking.infrastructure.persistence
import com.pokeailday.matchmaking.domain.BattleInvitation
import com.pokeailday.matchmaking.domain.BattleInvitationRepository
import com.pokeailday.matchmaking.domain.InvitationStatus
import org.jooq.Condition
import org.jooq.DSLContext
import org.springframework.stereotype.Repository
import java.time.Instant
import java.util.UUID

@Repository
class JooqBattleInvitationRepository(
    private val dsl: DSLContext,
    private val jpa: BattleInvitationJpaRepository,
) : BattleInvitationRepository {
    private val t = InvitationTables

    private fun query(
        condition: Condition,
        limit: Int? = null,
    ): List<BattleInvitation> {
        val query =
            dsl
                .select(t.id, t.sender, t.recipient, t.status, t.created, t.expires)
                .from(t.invitations)
                .where(condition.and(t.deleted.isNull))
                .orderBy(t.created.desc())
        val selected = if (limit == null) query else query.limit(limit)
        return selected.fetch {
            BattleInvitation(
                it[t.id]!!,
                it[t.sender]!!,
                it[t.recipient]!!,
                InvitationStatus.valueOf(it[t.status]!!),
                it[t.created]!!,
                it[t.expires]!!,
            )
        }
    }

    override fun find(id: UUID): BattleInvitation? = query(t.id.eq(id), 1).firstOrNull()

    override fun list(owner: UUID): List<BattleInvitation> {
        val owned = t.sender.eq(owner).or(t.recipient.eq(owner))
        return (query(owned.and(active(Instant.now()))) + query(owned, 100)).distinctBy { it.id }.sortedByDescending { it.createdAt }
    }

    private fun active(now: Instant): Condition = t.status.eq("PENDING").and(t.expires.gt(now))

    override fun sentSince(
        owner: UUID,
        since: Instant,
    ): Int =
        dsl.fetchCount(
            t.invitations,
            t.sender
                .eq(owner)
                .and(t.created.ge(since))
                .and(t.deleted.isNull),
        )

    override fun pendingSent(
        owner: UUID,
        now: Instant,
    ): Int =
        dsl.fetchCount(
            t.invitations,
            t.sender
                .eq(owner)
                .and(active(now))
                .and(t.deleted.isNull),
        )

    override fun activePair(
        first: UUID,
        second: UUID,
        now: Instant,
    ): Boolean =
        dsl.fetchExists(
            dsl
                .selectOne()
                .from(
                    t.invitations,
                ).where(
                    t.sender
                        .eq(
                            first,
                        ).and(t.recipient.eq(second))
                        .or(t.sender.eq(second).and(t.recipient.eq(first)))
                        .and(active(now))
                        .and(t.deleted.isNull),
                ),
        )

    override fun save(invitation: BattleInvitation) {
        val entity =
            jpa.findById(invitation.id).orElseGet {
                BattleInvitationEntity(
                    id = invitation.id,
                    senderId = invitation.senderId,
                    recipientId = invitation.recipientId,
                    expiresAt = invitation.expiresAt,
                )
            }
        entity.status = invitation.status
        entity.prepareUpdateTimestamp(Instant.now())
        jpa.save(entity)
    }

    override fun deleteAccount(owner: UUID) {
        dsl.deleteFrom(t.invitations).where(t.sender.eq(owner).or(t.recipient.eq(owner))).execute()
    }
}
