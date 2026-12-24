package com.pokeailday.identity.infrastructure.persistence

import com.pokeailday.identity.AccountDirectory
import com.pokeailday.identity.AccountProfile
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.api.response.DeviceInfoResponse
import com.pokeailday.identity.application.port.IdentityRepository
import com.pokeailday.identity.application.port.LoginAttempt
import com.pokeailday.identity.application.port.PendingLogin
import com.pokeailday.identity.application.port.ProviderFlow
import org.jooq.DSLContext
import org.jooq.DatePart
import org.jooq.JSONB
import org.jooq.impl.DSL.currentTimestamp
import org.jooq.impl.DSL.excluded
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.DSL.timestampAdd
import org.jooq.impl.SQLDataType
import org.springframework.dao.DuplicateKeyException
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Repository
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.ObjectMapper
import java.time.Instant
import java.util.UUID

@Repository
class JooqIdentityRepository(
    private val dsl: DSLContext,
    private val mapper: ObjectMapper,
) : IdentityRepository,
    AccountDirectory {
    private val loginCodes = table(name("login_codes"))
    private val sessions = table(name("device_sessions"))
    private val oauthStates = table(name("oauth_states"))
    private val oauthStateAdmission = table(name("oauth_state_admission"))
    private val users = table(name("app_users"))
    private val id = field(name("id"), SQLDataType.UUID)
    private val userId = field(name("user_id"), SQLDataType.UUID)
    private val deviceId = field(name("device_id"), SQLDataType.UUID)
    private val deviceName = field(name("device_name"), SQLDataType.VARCHAR)
    private val codeHash = field(name("code_hash"), SQLDataType.VARCHAR)
    private val tokenHash = field(name("token_hash"), SQLDataType.VARCHAR)
    private val stateHash = field(name("state_hash"), SQLDataType.VARCHAR)
    private val callbackUri = field(name("callback_uri"), SQLDataType.VARCHAR)
    private val singleton = field(name("singleton"), SQLDataType.BOOLEAN)
    private val expiresAt = field(name("expires_at"), SQLDataType.INSTANT)
    private val consumedAt = field(name("consumed_at"), SQLDataType.INSTANT)
    private val revokedAt = field(name("revoked_at"), SQLDataType.INSTANT)
    private val createdAt = field(name("created_at"), SQLDataType.INSTANT)
    private val lastSeenAt = field(name("last_seen_at"), SQLDataType.INSTANT)
    private val updatedAt = field(name("updated_at"), SQLDataType.INSTANT)
    private val githubUserId = field(name("github_user_id"), SQLDataType.BIGINT)
    private val githubLogin = field(name("github_login"), SQLDataType.VARCHAR)
    private val googleSub = field(name("google_sub"), SQLDataType.VARCHAR)
    private val tickets = table(name("login_tickets"))
    private val ticketHash = field(name("ticket_hash"), SQLDataType.VARCHAR)
    private val stage = field(name("stage"), SQLDataType.VARCHAR)
    private val linkSession = field(name("link_session_id"), SQLDataType.UUID)
    private val ticketOwner = field(name("existing_owner"), SQLDataType.UUID)
    private val payload = field(name("payload"), SQLDataType.JSONB)
    private val now = currentTimestamp().cast(SQLDataType.INSTANT)

    override fun profiles(ids: Set<UUID>): Map<UUID, AccountProfile> =
        if (ids.isEmpty()) {
            emptyMap()
        } else {
            dsl
                .select(id, githubLogin, googleSub.isNotNull)
                .from(users)
                .where(id.`in`(ids))
                .fetch {
                    val owner = it[id]!!
                    val login = it[githubLogin]
                    val providers =
                        buildList {
                            if (login != null) add("github")
                            if (it.value3() == true) add("google")
                        }
                    AccountProfile(owner, login ?: "Trainer-${owner.toString().take(8)}", login, providers)
                }.associateBy { it.id }
        }

    override fun lockAccounts(ids: Set<UUID>) {
        ids.sorted().forEach { accountId ->
            lockExistingAccount(accountId)
        }
    }

    override fun lockExistingAccount(userId: UUID): Boolean =
        dsl
            .select(id)
            .from(users)
            .where(id.eq(userId))
            .forUpdate()
            .fetchOne() != null

    override fun deleteAccount(userId: UUID) {
        val devices = dsl.select(deviceId).from(sessions).where(this.userId.eq(userId))
        // Pending tickets for new devices are also deleted via their verified owner FK.
        dsl.deleteFrom(tickets).where(deviceId.`in`(devices)).execute()
        dsl.deleteFrom(oauthStates).where(deviceId.`in`(devices)).execute()
        dsl.deleteFrom(loginCodes).where(this.userId.eq(userId)).execute()
        dsl.deleteFrom(sessions).where(this.userId.eq(userId)).execute()
        dsl.deleteFrom(users).where(id.eq(userId)).execute()
    }

    override fun consumeLoginCode(hash: String): Triple<UUID, UUID, String>? =
        dsl
            .update(loginCodes)
            .set(consumedAt, now)
            .where(codeHash.eq(hash).and(consumedAt.isNull).and(expiresAt.gt(now)))
            .returningResult(userId, deviceId, deviceName)
            .fetchOne { Triple(it.value1()!!, it.value2()!!, it.value3()!!) }

    override fun revokeToken(
        sessionId: UUID,
        hash: String,
    ): Boolean =
        dsl
            .update(sessions)
            .set(revokedAt, now)
            .where(id.eq(sessionId).and(tokenHash.eq(hash)).and(revokedAt.isNull))
            .execute() == 1

    override fun deviceName(sessionId: UUID): String =
        dsl
            .select(deviceName)
            .from(sessions)
            .where(id.eq(sessionId))
            .fetchSingle(deviceName)!!

    override fun sessions(userId: UUID): List<DeviceInfoResponse> =
        dsl
            .select(deviceId, deviceName, createdAt, lastSeenAt)
            .distinctOn(deviceId)
            .from(sessions)
            .where(
                this.userId
                    .eq(userId)
                    .and(revokedAt.isNull)
                    .and(expiresAt.gt(now)),
            ).orderBy(deviceId, lastSeenAt.desc())
            .fetch { DeviceInfoResponse(it.value1()!!, it.value2()!!, it.value3()!!, it.value4()!!) }

    override fun revokeSession(sessionId: UUID) {
        dsl
            .update(sessions)
            .set(revokedAt, now)
            .where(id.eq(sessionId))
            .execute()
    }

    override fun revokeDevice(
        userId: UUID,
        deviceId: UUID,
    ): Int =
        dsl
            .update(sessions)
            .set(revokedAt, now)
            .where(
                this.userId
                    .eq(userId)
                    .and(this.deviceId.eq(deviceId))
                    .and(revokedAt.isNull),
            ).execute()

    override fun insertSession(
        userId: UUID,
        deviceId: UUID,
        deviceName: String,
        tokenHash: String,
        expires: Instant,
    ) {
        dsl
            .insertInto(sessions)
            .columns(id, this.userId, this.deviceId, this.deviceName, this.tokenHash, expiresAt)
            .values(UUID.randomUUID(), userId, deviceId, deviceName, tokenHash, expires)
            .execute()
    }

    override fun authenticate(hash: String): AuthenticatedDevice? =
        dsl
            .select(userId, id, deviceId)
            .from(sessions)
            .where(tokenHash.eq(hash).and(revokedAt.isNull).and(expiresAt.gt(now)))
            .fetchOne { AuthenticatedDevice(it.value1()!!, it.value2()!!, it.value3()!!) }

    override fun touch(sessionId: UUID) {
        dsl
            .update(sessions)
            .set(lastSeenAt, now)
            .where(id.eq(sessionId))
            .execute()
    }

    override fun lockOAuthStateAdmission() {
        dsl
            .select(singleton)
            .from(oauthStateAdmission)
            .forUpdate()
            .fetchSingle()
    }

    override fun deleteExpiredOAuthStates() {
        dsl.deleteFrom(oauthStates).where(expiresAt.le(now)).execute()
        dsl.deleteFrom(tickets).where(expiresAt.le(now)).execute()
    }

    override fun hasOAuthStateCapacity(maximum: Int): Boolean {
        val capacityThreshold =
            dsl
                .selectOne()
                .from(oauthStates)
                .unionAll(dsl.selectOne().from(tickets))
                .limit(1)
                .offset(maximum - 1)
        return !dsl.fetchExists(capacityThreshold)
    }

    override fun putAttempt(
        hash: String,
        attempt: LoginAttempt,
    ) = putTicket(hash, "attempt", attempt.deviceId, attempt.linkSessionId, attempt, 5)

    override fun takeAttempt(hash: String): LoginAttempt? = takeTicket(hash, "attempt", LoginAttempt::class.java)

    override fun putFlow(
        hash: String,
        flow: ProviderFlow,
    ) = putTicket(hash, "flow", flow.deviceId, flow.attempt?.linkSessionId, flow, 10)

    override fun takeFlow(hash: String): ProviderFlow? = takeTicket(hash, "flow", ProviderFlow::class.java)

    override fun putPending(
        hash: String,
        pending: PendingLogin,
    ) {
        val flow = pending.flow
        val subject =
            when (flow.provider) {
                "github" -> githubUserId.eq(pending.subject.toLong())
                "google" -> googleSub.eq(pending.subject)
                else -> throw ResponseStatusException(HttpStatus.BAD_REQUEST, "UNKNOWN_PROVIDER")
            }
        val owner =
            dsl
                .select(id)
                .from(users)
                .where(subject)
                .fetchOne(id)
        putTicket(hash, "pending", flow.deviceId, flow.attempt?.linkSessionId, pending.copy(existingOwner = owner), 2, owner)
    }

    override fun takePending(hash: String): PendingLogin? = takeTicket(hash, "pending", PendingLogin::class.java)

    private fun putTicket(
        hash: String,
        kind: String,
        device: UUID,
        session: UUID?,
        value: Any,
        minutes: Int,
        owner: UUID? = null,
    ) {
        if (session != null) {
            val valid =
                dsl
                    .select(id)
                    .from(sessions)
                    .where(id.eq(session).and(revokedAt.isNull).and(expiresAt.gt(now)))
                    .forKeyShare()
                    .fetchOne()
            if (valid == null) unauthorized()
        }
        dsl
            .insertInto(tickets)
            .set(ticketHash, hash)
            .set(stage, kind)
            .set(deviceId, device)
            .set(linkSession, session)
            .set(ticketOwner, owner)
            .set(payload, JSONB.valueOf(mapper.writeValueAsString(value)))
            .set(expiresAt, timestampAdd(currentTimestamp(), minutes, DatePart.MINUTE).cast(SQLDataType.INSTANT))
            .execute()
    }

    private fun <T : Any> takeTicket(
        hash: String,
        kind: String,
        type: Class<T>,
    ): T? =
        dsl
            .deleteFrom(tickets)
            .where(ticketHash.eq(hash).and(stage.eq(kind)).and(expiresAt.gt(now)))
            .returningResult(payload)
            .fetchOne { mapper.readValue(it[payload]!!.data(), type) }

    override fun resolveIdentity(
        provider: String,
        subject: String,
        githubLogin: String?,
        linkSessionId: UUID?,
        existingOwner: UUID?,
    ): UUID {
        require(subject.isNotBlank() && subject.length <= 255)
        val github =
            when (provider) {
                "github" -> {
                    require(!githubLogin.isNullOrBlank() && githubLogin.length <= 100)
                    subject.toLong().also { require(it > 0) }
                }

                "google" -> {
                    null
                }

                else -> {
                    throw ResponseStatusException(HttpStatus.BAD_REQUEST, "UNKNOWN_PROVIDER")
                }
            }
        // A consumed ticket may race withdrawal. Never turn that previously verified login into signup.
        if (existingOwner != null) {
            if (linkSessionId != null) {
                if (lockSessionOwner(linkSessionId) != existingOwner) conflict()
            } else if (!lockExistingAccount(existingOwner)) {
                unauthorized()
            }
            val same = if (github != null) githubUserId.eq(github) else googleSub.eq(subject)
            if (!dsl.fetchExists(users, id.eq(existingOwner).and(same))) unauthorized()
        }
        if (linkSessionId == null) {
            return if (github != null) upsertGitHubUser(github, requireNotNull(githubLogin)) else upsertGoogleUser(subject)
        }
        val owner = lockSessionOwner(linkSessionId)
        val same = if (github != null) githubUserId.eq(github) else googleSub.eq(subject)
        val missing = if (github != null) githubUserId.isNull else googleSub.isNull
        if (dsl.fetchExists(users, same.and(id.ne(owner)))) conflict()
        // The account lock prevents replacement. Unique indexes arbitrate races on different accounts.
        try {
            val update = dsl.update(users).set(updatedAt, now)
            if (github == null) {
                update.set(googleSub, subject)
            } else {
                update.set(githubUserId, github).set(this.githubLogin, githubLogin)
            }
            if (update.where(id.eq(owner).and(missing.or(same))).execute() != 1) conflict()
        } catch (_: DuplicateKeyException) {
            conflict()
        }
        return owner
    }

    private fun lockSessionOwner(session: UUID): UUID {
        // Match deletion's account-before-session lock order, then recheck revocation under lock.
        val owner =
            dsl
                .select(userId)
                .from(sessions)
                .where(id.eq(session))
                .fetchOne(userId) ?: unauthorized()
        if (!lockExistingAccount(owner)) unauthorized()
        return dsl
            .select(userId)
            .from(sessions)
            .where(
                id
                    .eq(session)
                    .and(userId.eq(owner))
                    .and(revokedAt.isNull)
                    .and(expiresAt.gt(now)),
            ).forUpdate()
            .fetchOne(userId) ?: unauthorized()
    }

    private fun unauthorized(): Nothing = throw ResponseStatusException(HttpStatus.UNAUTHORIZED, "LINK_SESSION_INVALID")

    private fun conflict(): Nothing = throw ResponseStatusException(HttpStatus.CONFLICT, "IDENTITY_CONFLICT")

    private fun upsertGoogleUser(subject: String): UUID =
        dsl
            .insertInto(users)
            .columns(id, googleSub)
            .values(UUID.randomUUID(), subject)
            .onConflict(googleSub)
            .doUpdate()
            .set(updatedAt, now)
            .returningResult(id)
            .fetchSingle(id)!!

    override fun insertOAuthState(
        hash: String,
        deviceId: UUID,
        deviceName: String,
        callbackUri: String,
        expires: Instant,
    ) {
        dsl
            .insertInto(oauthStates)
            .columns(stateHash, this.deviceId, this.deviceName, this.callbackUri, expiresAt)
            .values(hash, deviceId, deviceName, callbackUri, expires)
            .execute()
    }

    override fun consumeOAuthState(hash: String): Triple<UUID, String, String>? =
        dsl
            .deleteFrom(oauthStates)
            .where(stateHash.eq(hash).and(expiresAt.gt(now)))
            .returningResult(deviceId, deviceName, callbackUri)
            .fetchOne { Triple(it.value1()!!, it.value2()!!, it.value3()!!) }

    override fun upsertGitHubUser(
        githubId: Long,
        login: String,
    ): UUID =
        dsl
            .insertInto(users)
            .columns(id, githubUserId, githubLogin)
            .values(UUID.randomUUID(), githubId, login)
            .onConflict(githubUserId)
            .doUpdate()
            .set(githubLogin, excluded(githubLogin))
            .set(updatedAt, now)
            .returningResult(id)
            .fetchSingle(id)!!

    override fun insertLoginCode(
        hash: String,
        userId: UUID,
        deviceId: UUID,
        deviceName: String,
        expires: Instant,
    ) {
        dsl
            .insertInto(loginCodes)
            .columns(codeHash, this.userId, this.deviceId, this.deviceName, expiresAt)
            .values(hash, userId, deviceId, deviceName, expires)
            .execute()
    }
}
