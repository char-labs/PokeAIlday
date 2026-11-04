package com.pokeailday.gamesync.infrastructure

import com.pokeailday.gamesync.api.response.GameSaveResponse
import org.jooq.DSLContext
import org.jooq.impl.DSL.function
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.`val`
import org.jooq.impl.SQLDataType
import org.springframework.stereotype.Repository
import tools.jackson.databind.JsonNode
import tools.jackson.databind.ObjectMapper
import java.time.Instant
import java.util.UUID

@Repository
class GameSaveRepository(
    private val dsl: DSLContext,
    private val mapper: ObjectMapper,
    private val commands: GameSaveJpaRepository,
    private val localLocks: GameSaveTransactionLock,
) {
    fun lock(userId: UUID) {
        localLocks.acquire(userId)
        // Serialize first writes too: SELECT FOR UPDATE cannot lock a row that does not exist yet.
        val hash = function(name("hashtext"), SQLDataType.INTEGER, `val`(userId.toString()))
        val advisoryLock = function(name("pg_advisory_xact_lock"), SQLDataType.OTHER, hash)
        dsl.select(advisoryLock).fetch()
    }

    fun find(
        userId: UUID,
        lock: Boolean = false,
    ): GameSaveResponse? {
        val query =
            dsl
                .select(GameSyncTables.version, GameSyncTables.schemaVersion, GameSyncTables.state, GameSyncTables.updatedAt)
                .from(GameSyncTables.saves)
                .where(GameSyncTables.userId.eq(userId).and(GameSyncTables.deletedAt.isNull))
        val row = (if (lock) query.forUpdate() else query).fetchOne() ?: return null
        return GameSaveResponse(
            row.value1()!!,
            row.value2()!!,
            mapper.readTree(row.value3()!!.data()),
            row.value4()!!,
        )
    }

    fun save(
        userId: UUID,
        version: Long,
        schemaVersion: Int,
        state: JsonNode,
    ): GameSaveResponse {
        val entity = commands.findById(userId).orElseGet { GameSaveEntity(userId = userId) }
        entity.version = version
        entity.schemaVersion = schemaVersion
        entity.state = mapper.writeValueAsString(state)
        entity.prepareUpdateTimestamp(Instant.now())
        val saved = commands.save(entity)
        return GameSaveResponse(version, schemaVersion, state, saved.updatedAt)
    }
}
