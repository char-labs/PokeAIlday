package com.pokeailday.gamesync.infrastructure
import com.pokeailday.gamesync.domain.activity.DesktopActivityState
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.springframework.stereotype.Repository
import java.time.Instant
import java.time.ZoneOffset
import java.util.UUID

@Repository
class DesktopActivityRepository(
    private val dsl: DSLContext,
) {
    private val records = table(name("desktop_activity"))
    private val ownerId = field(name("owner_id"), SQLDataType.UUID)
    private val day = field(name("reward_day"), SQLDataType.LOCALDATE)
    private val xp = field(name("xp"), SQLDataType.INTEGER)
    private val seconds = field(name("seconds"), SQLDataType.INTEGER)
    private val lastAt = field(name("last_at"), SQLDataType.INSTANT)
    private val device = field(name("device_id"), SQLDataType.UUID)
    private val lastCliAt = field(name("last_cli_at"), SQLDataType.INSTANT)

    fun deleteOwner(owner: UUID) {
        dsl.deleteFrom(records).where(ownerId.eq(owner)).execute()
    }

    fun find(owner: UUID): DesktopActivityState? =
        dsl
            .select(day, xp, seconds, lastAt, device, lastCliAt)
            .from(records)
            .where(ownerId.eq(owner))
            .fetchOne()
            ?.let {
                DesktopActivityState(it.value1()!!, it.value2()!!, it.value3()!!, it.value4(), it.value5(), it.value6())
            }

    fun save(
        owner: UUID,
        state: DesktopActivityState,
    ) {
        dsl
            .insertInto(records)
            .columns(ownerId, day, xp, seconds, lastAt, device, lastCliAt)
            .values(owner, state.day, state.xp, state.seconds, state.lastAt, state.device, state.lastCliAt)
            .onConflict(ownerId)
            .doUpdate()
            .set(day, state.day)
            .set(xp, state.xp)
            .set(seconds, state.seconds)
            .set(lastAt, state.lastAt)
            .set(device, state.device)
            .set(lastCliAt, state.lastCliAt)
            .execute()
    }

    /** The caller holds the same account transaction lock used by token activity. */
    fun recordCli(
        owner: UUID,
        now: Instant,
    ) {
        val old = find(owner) ?: DesktopActivityState(now.atOffset(ZoneOffset.UTC).toLocalDate())
        save(owner, old.copy(seconds = 0, lastAt = null, lastCliAt = now))
    }
}
