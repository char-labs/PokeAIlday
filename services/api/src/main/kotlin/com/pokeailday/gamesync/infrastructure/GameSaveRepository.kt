package com.pokeailday.gamesync.infrastructure

import com.pokeailday.gamesync.GameSaveResponse
import org.jooq.DSLContext
import org.springframework.stereotype.Repository
import tools.jackson.databind.JsonNode
import tools.jackson.databind.ObjectMapper
import java.util.UUID

@Repository
class GameSaveRepository(private val dsl: DSLContext, private val mapper: ObjectMapper) {
    fun lock(userId: UUID) {
        // Serialize first writes too: SELECT FOR UPDATE cannot lock a row that does not exist yet.
        dsl.fetch("SELECT pg_advisory_xact_lock(hashtext(?))", userId.toString())
    }

    fun find(userId: UUID, lock: Boolean = false): GameSaveResponse? {
        val query = "SELECT version, schema_version, state, updated_at FROM game_saves WHERE user_id = ?" +
            if (lock) " FOR UPDATE" else ""
        val row = dsl.fetchOne(query, userId) ?: return null
        return GameSaveResponse(
            row.get("version", Long::class.java),
            row.get("schema_version", Int::class.java),
            mapper.readTree(row.get("state", String::class.java)),
            row.get("updated_at", java.time.OffsetDateTime::class.java).toInstant(),
        )
    }

    fun save(userId: UUID, version: Long, schemaVersion: Int, state: JsonNode): GameSaveResponse {
        val row = dsl.fetchOne(
            """INSERT INTO game_saves(user_id, version, schema_version, state, updated_at)
               VALUES (?, ?, ?, ?::jsonb, CURRENT_TIMESTAMP)
               ON CONFLICT (user_id) DO UPDATE SET version = EXCLUDED.version,
                 schema_version = EXCLUDED.schema_version, state = EXCLUDED.state, updated_at = CURRENT_TIMESTAMP
               RETURNING version, schema_version, state, updated_at""".trimIndent(),
            userId, version, schemaVersion, mapper.writeValueAsString(state),
        ) ?: throw IllegalStateException("Save write returned no row")
        return GameSaveResponse(
            row.get("version", Long::class.java),
            row.get("schema_version", Int::class.java),
            mapper.readTree(row.get("state", String::class.java)),
            row.get("updated_at", java.time.OffsetDateTime::class.java).toInstant(),
        )
    }
}
