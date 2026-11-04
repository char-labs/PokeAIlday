package com.pokeailday.realtime.infrastructure.persistence

import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.realtime.application.port.SaveVersionProjection
import org.jooq.DSLContext
import org.jooq.impl.DSL.excluded
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.springframework.stereotype.Repository

@Repository
class JooqSaveVersionProjection(
    private val dsl: DSLContext,
) : SaveVersionProjection {
    private val versions = table(name("realtime_save_versions"))
    private val ownerId = field(name("owner_id"), SQLDataType.UUID)
    private val saveVersion = field(name("save_version"), SQLDataType.BIGINT)
    private val storedVersion = field(name("realtime_save_versions", "save_version"), SQLDataType.BIGINT)
    private val updatedAt = field(name("updated_at"), SQLDataType.INSTANT)
    private val eventId = field(name("event_id"), SQLDataType.UUID)

    override fun advance(event: GameSaveChanged) {
        dsl
            .insertInto(versions)
            .columns(ownerId, saveVersion, updatedAt, eventId)
            .values(event.ownerId, event.version, event.updatedAt, event.eventId)
            .onConflict(ownerId)
            .doUpdate()
            .set(saveVersion, excluded(saveVersion))
            .set(updatedAt, excluded(updatedAt))
            .set(eventId, excluded(eventId))
            .where(storedVersion.lt(event.version))
            .execute()
    }
}
