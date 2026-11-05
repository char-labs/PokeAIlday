package com.pokeailday.gamesync.infrastructure.pvp

import com.pokeailday.battle.api.BattleSeedVault
import com.pokeailday.gamesync.domain.pvp.PvpMatch
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Repository
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.ObjectMapper
import java.time.Instant
import java.util.UUID

@Repository
class PvpRepository(
    private val dsl: DSLContext,
    private val mapper: ObjectMapper,
    private val seeds: BattleSeedVault,
) {
    fun find(
        id: UUID,
        lock: Boolean = false,
    ): PvpMatch? {
        val query = dsl.select(PvpTable.state).from(PvpTable.matches).where(PvpTable.id.eq(id))
        val row = (if (lock) query.forUpdate() else query).fetchOne() ?: return null
        val stored = mapper.readValue(row.value1()!!.data(), PvpMatch::class.java)
        return stored.copy(seed = seeds.reveal(stored.seed))
    }

    fun latest(owner: UUID): PvpMatch? {
        val id =
            dsl
                .select(PvpTable.id)
                .from(PvpTable.matches)
                .where(PvpTable.first.eq(owner).or(PvpTable.second.eq(owner)))
                .orderBy(PvpTable.updatedAt.desc())
                .limit(1)
                .fetchOne()
                ?.value1() ?: return null
        return find(id)
    }

    fun requireAvailable(owner: UUID) {
        if (dsl.fetchExists(
                dsl
                    .selectOne()
                    .from(PvpTable.matches)
                    .where(PvpTable.first.eq(owner).or(PvpTable.second.eq(owner)))
                    .and(PvpTable.status.eq("ACTIVE")),
            )
        ) {
            throw ResponseStatusException(HttpStatus.CONFLICT, "PVP_ACTIVE")
        }
    }

    fun activeIds(): List<UUID> =
        dsl
            .select(PvpTable.id)
            .from(PvpTable.matches)
            .where(PvpTable.status.eq("ACTIVE").and(PvpTable.checkAt.le(Instant.now())))
            .orderBy(PvpTable.checkAt)
            .limit(500)
            .fetch(PvpTable.id)
            .filterNotNull()

    fun save(match: PvpMatch) {
        val encoded = JSONB.valueOf(mapper.writeValueAsString(match.copy(seed = seeds.protect(match.seed))))
        val checkAt =
            if (match.failureCode != null || match.choices().size == 2 ||
                match.choices().any { it.request.kind == "FORFEIT" }
            ) {
                Instant.now()
            } else {
                match.deadline
            }
        dsl
            .insertInto(PvpTable.matches)
            .set(PvpTable.id, match.id)
            .set(PvpTable.first, match.participants[0].owner)
            .set(PvpTable.second, match.participants[1].owner)
            .set(PvpTable.status, match.status)
            .set(PvpTable.state, encoded)
            .set(PvpTable.updatedAt, Instant.now())
            .set(PvpTable.checkAt, checkAt)
            .onConflict(PvpTable.id)
            .doUpdate()
            .set(PvpTable.status, match.status)
            .set(PvpTable.state, encoded)
            .set(PvpTable.updatedAt, Instant.now())
            .set(PvpTable.checkAt, checkAt)
            .execute()
    }

    fun failure(
        id: UUID,
        turn: Int,
        code: String,
    ) {
        dsl
            .insertInto(table("pvp_failures"))
            .set(field("id", SQLDataType.UUID), UUID.randomUUID())
            .set(field("battle_id", SQLDataType.UUID), id)
            .set(field("turn_number", SQLDataType.INTEGER), turn)
            .set(field("error_code", SQLDataType.VARCHAR), code.take(120))
            .execute()
    }

    fun deleteOwner(owner: UUID) {
        val ids =
            dsl
                .select(PvpTable.id)
                .from(PvpTable.matches)
                .where(PvpTable.first.eq(owner).or(PvpTable.second.eq(owner)))
        dsl
            .deleteFrom(table("pvp_failures"))
            .where(field("battle_id", SQLDataType.UUID).`in`(ids))
            .execute()
        dsl.deleteFrom(PvpTable.matches).where(PvpTable.first.eq(owner).or(PvpTable.second.eq(owner))).execute()
    }
}
