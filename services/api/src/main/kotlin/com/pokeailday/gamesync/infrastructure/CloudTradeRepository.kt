package com.pokeailday.gamesync.infrastructure

import com.pokeailday.gamesync.api.response.CloudTradeResponse
import com.pokeailday.identity.AccountDeleting
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.springframework.context.event.EventListener
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Repository
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.ObjectMapper
import java.time.Instant
import java.util.UUID

@Repository
class CloudTradeRepository(
    private val dsl: DSLContext,
    private val mapper: ObjectMapper,
) {
    private val trades = table("cloud_trade")
    private val owners = table("cloud_member_owner")
    private val id = field("id", SQLDataType.UUID)
    private val sender = field(name("cloud_trade", "sender"), SQLDataType.UUID)
    private val recipient = field(name("cloud_trade", "recipient"), SQLDataType.UUID)
    private val expires = field("expires_at", SQLDataType.INSTANT)
    private val receipt = field("receipt", SQLDataType.JSONB)
    private val member = field("member_id", SQLDataType.UUID)
    private val owner = field("owner_id", SQLDataType.UUID)

    private fun involved(user: UUID) = sender.eq(user).or(recipient.eq(user))

    private fun decode(json: JSONB) = mapper.readValue(json.data(), CloudTradeResponse::class.java)

    fun list(user: UUID): List<CloudTradeResponse> =
        dsl
            .select(receipt)
            .from(trades)
            .where(involved(user))
            .orderBy(expires.desc())
            .limit(30)
            .fetch { decode(it.value1()!!) }

    fun find(key: UUID): CloudTradeResponse? =
        dsl
            .select(receipt)
            .from(trades)
            .where(id.eq(key))
            .fetchOne { decode(it.value1()!!) }

    fun recent(user: UUID) = dsl.fetchCount(trades, sender.eq(user).and(expires.ge(Instant.now())))

    fun save(value: CloudTradeResponse) {
        val json = JSONB.valueOf(mapper.writeValueAsString(value.copy(firstPet = null, secondPet = null)))
        val rows =
            dsl
                .insertInto(trades)
                .set(id, value.id)
                .set(sender, value.sender)
                .set(recipient, value.recipient)
                .set(expires, value.expiresAt)
                .set(receipt, json)
                .onConflict(id)
                .doUpdate()
                .set(receipt, json)
                .where(sender.eq(value.sender).and(recipient.eq(value.recipient)))
                .execute()
        if (rows != 1) conflict()
    }

    fun checkOwnership(
        user: UUID,
        ids: Set<UUID>,
    ) {
        if (ids.isNotEmpty() && dsl.fetchExists(owners, member.`in`(ids).and(owner.ne(user)))) conflict()
    }

    fun register(
        user: UUID,
        pet: UUID,
    ) {
        dsl
            .insertInto(owners)
            .set(member, pet)
            .set(owner, user)
            .onConflictDoNothing()
            .execute()
        checkOwnership(user, setOf(pet))
    }

    fun transfer(
        pet: UUID,
        from: UUID,
        to: UUID,
    ) {
        if (dsl
                .update(owners)
                .set(owner, to)
                .where(member.eq(pet).and(owner.eq(from)))
                .execute() != 1
        ) {
            conflict()
        }
    }

    @EventListener
    fun delete(event: AccountDeleting) {
        dsl.deleteFrom(trades).where(involved(event.userId)).execute()
        dsl.deleteFrom(owners).where(owner.eq(event.userId)).execute()
    }

    private fun conflict(): Nothing = throw ResponseStatusException(HttpStatus.CONFLICT, "OWNERSHIP_CONFLICT")
}
