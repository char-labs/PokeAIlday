package com.pokeailday.gamesync.infrastructure

import com.pokeailday.gamesync.api.request.ActivityRangeRequest
import com.pokeailday.gamesync.domain.activity.ActivityRangeConflict
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.springframework.stereotype.Repository
import java.util.UUID

@Repository
class ActivityRangeRepository(
    private val dsl: DSLContext,
) {
    private val ranges = table(name("game_activity_ranges"))
    private val ownerId = field(name("owner_id"), SQLDataType.UUID)
    private val eventId = field(name("event_id"), SQLDataType.UUID)
    private val sourceKey = field(name("source_key"), SQLDataType.VARCHAR)
    private val startCredit = field(name("start_credit"), SQLDataType.BIGINT)
    private val endCredit = field(name("end_credit"), SQLDataType.BIGINT)

    fun deleteOwner(owner: UUID) {
        dsl.deleteFrom(ranges).where(ownerId.eq(owner)).execute()
    }

    /** Call only while holding the account's transaction lock. */
    fun append(
        owner: UUID,
        activity: ActivityRangeRequest,
    ): Long {
        val prior =
            dsl
                .select(sourceKey, startCredit, endCredit)
                .from(ranges)
                .where(ownerId.eq(owner).and(eventId.eq(activity.eventId)))
                .fetchOne()
        if (prior != null) {
            if (prior.value1() != activity.sourceKey || prior.value2() != activity.startCredit || prior.value3() != activity.endCredit) {
                throw ActivityRangeConflict()
            }
            return 0
        }
        val overlaps =
            dsl
                .select(startCredit, endCredit)
                .from(ranges)
                .where(
                    ownerId
                        .eq(owner)
                        .and(sourceKey.eq(activity.sourceKey))
                        .and(startCredit.lt(activity.endCredit))
                        .and(endCredit.gt(activity.startCredit)),
                ).orderBy(startCredit, endCredit)
                .fetch()
        var cursor = activity.startCredit
        var uncovered = 0L
        for (overlap in overlaps) {
            val start = maxOf(activity.startCredit, overlap.value1()!!)
            val end = minOf(activity.endCredit, overlap.value2()!!)
            if (start > cursor) uncovered = Math.addExact(uncovered, start - cursor)
            cursor = maxOf(cursor, end)
        }
        uncovered = Math.addExact(uncovered, activity.endCredit - cursor)
        dsl
            .insertInto(ranges)
            .columns(ownerId, eventId, sourceKey, startCredit, endCredit)
            .values(owner, activity.eventId, activity.sourceKey, activity.startCredit, activity.endCredit)
            .execute()
        return uncovered
    }
}
