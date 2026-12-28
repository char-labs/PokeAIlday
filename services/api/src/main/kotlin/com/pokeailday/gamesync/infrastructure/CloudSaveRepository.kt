package com.pokeailday.gamesync.infrastructure

import com.pokeailday.gamesync.api.response.CloudHistoryResponse
import com.pokeailday.gamesync.api.response.CloudSaveResponse
import com.pokeailday.gamesync.api.response.DashboardResponse
import com.pokeailday.gamesync.domain.snapshot.CloudState
import com.pokeailday.gamesync.infrastructure.GameSyncTables.schemaVersion
import com.pokeailday.gamesync.infrastructure.GameSyncTables.state
import com.pokeailday.gamesync.infrastructure.GameSyncTables.updatedAt
import com.pokeailday.gamesync.infrastructure.GameSyncTables.userId
import com.pokeailday.gamesync.infrastructure.GameSyncTables.version
import com.pokeailday.gamesync.infrastructure.pvp.PvpTable
import com.pokeailday.identity.AccountDeleting
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.count
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.jsonbGetAttributeAsText
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.springframework.context.event.EventListener
import org.springframework.stereotype.Repository
import org.springframework.transaction.annotation.Propagation
import org.springframework.transaction.annotation.Transactional
import tools.jackson.databind.ObjectMapper
import java.util.UUID

@Repository
class CloudSaveRepository(
    private val dsl: DSLContext,
    private val mapper: ObjectMapper,
) {
    private val versions = table(name("cloud_save_versions"))
    private val dashboards = table(name("cloud_dashboard_preferences"))
    private val template = field(name("template"), SQLDataType.VARCHAR)
    private val alignment = field(name("alignment"), SQLDataType.VARCHAR)

    fun latest(userId: UUID): CloudSaveResponse? = read(userId, null)

    fun read(
        owner: UUID,
        revision: Long?,
    ): CloudSaveResponse? {
        val query = dsl.select(version, schemaVersion, state, updatedAt).from(versions).where(userId.eq(owner))
        if (revision != null) query.and(version.eq(revision))
        val row = query.orderBy(version.desc()).limit(1).fetchOne() ?: return null
        return CloudSaveResponse(
            row.value1()!!,
            row.value2()!!,
            mapper.readValue(row.value3()!!.data(), CloudState::class.java),
            row.value4()!!,
        )
    }

    /** Callers must lock the owner account before reading the current version and writing its successor. */
    @Transactional(propagation = Propagation.MANDATORY)
    fun append(
        userId: UUID,
        version: Long,
        state: CloudState,
    ): CloudSaveResponse {
        val timestamp =
            dsl
                .insertInto(versions)
                .set(GameSyncTables.userId, userId)
                .set(GameSyncTables.version, version)
                .set(schemaVersion, 1)
                .set(GameSyncTables.state, JSONB.valueOf(mapper.writeValueAsString(state)))
                .returningResult(updatedAt)
                .fetchSingle()
                .value1()!!
        dsl
            .deleteFrom(versions)
            .where(GameSyncTables.userId.eq(userId).and(GameSyncTables.version.le(version - RETAINED_VERSIONS)))
            .execute()
        return CloudSaveResponse(version, 1, state, timestamp)
    }

    fun dashboard(owner: UUID): DashboardResponse =
        dsl
            .select(template, alignment)
            .from(dashboards)
            .where(userId.eq(owner))
            .fetchOne { DashboardResponse(it.value1()!!, it.value2()!!) }
            ?: DashboardResponse("classic", "center")

    fun updateDashboard(
        owner: UUID,
        settings: DashboardResponse,
    ) {
        dsl
            .insertInto(dashboards)
            .set(userId, owner)
            .set(template, settings.template)
            .set(alignment, settings.alignment)
            .onConflict(userId)
            .doUpdate()
            .set(template, settings.template)
            .set(alignment, settings.alignment)
            .execute()
    }

    fun history(owner: UUID): CloudHistoryResponse {
        val winner = jsonbGetAttributeAsText(PvpTable.state, "winner")
        val results =
            dsl
                .select(
                    count().filterWhere(winner.eq(owner.toString())),
                    count().filterWhere(winner.ne(owner.toString())),
                    count().filterWhere(winner.isNull),
                ).from(PvpTable.matches)
                .where(PvpTable.first.eq(owner).or(PvpTable.second.eq(owner)))
                .and(PvpTable.status.eq("FINISHED"))
                .fetchSingle()
        val local =
            dsl
                .select(
                    jsonbGetAttributeAsText(state, "rematchWins"),
                    jsonbGetAttributeAsText(state, "leagueWins"),
                ).from(versions)
                .where(userId.eq(owner))
                .orderBy(version.desc())
                .limit(1)
                .fetchOne()
        return CloudHistoryResponse(
            results.value1()!!,
            results.value2()!!,
            results.value3()!!,
            local?.value1()?.let { mapper.readTree(it).size() } ?: 0,
            local?.value2()?.toIntOrNull() ?: 0,
        )
    }

    @EventListener
    fun delete(event: AccountDeleting) {
        dsl.deleteFrom(versions).where(userId.eq(event.userId)).execute()
        dsl.deleteFrom(dashboards).where(userId.eq(event.userId)).execute()
    }

    private companion object {
        const val RETAINED_VERSIONS = 5
    }
}
