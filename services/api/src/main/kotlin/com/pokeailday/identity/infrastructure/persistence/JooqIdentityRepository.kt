package com.pokeailday.identity.infrastructure.persistence

import com.pokeailday.identity.AccountDirectory
import com.pokeailday.identity.AccountProfile
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.api.response.DeviceInfoResponse
import com.pokeailday.identity.application.LoginGrant
import com.pokeailday.identity.application.OAuthAttempt
import com.pokeailday.identity.application.port.IdentityRepository
import org.jooq.DSLContext
import org.jooq.impl.DSL.currentTimestamp
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.springframework.stereotype.Repository
import java.time.Instant
import java.util.UUID

@Repository
class JooqIdentityRepository(
    private val dsl: DSLContext,
) : IdentityRepository,
    AccountDirectory {
    private val loginCodes = table(name("login_codes"))
    private val sessions = table(name("device_sessions"))
    private val oauthStates = table(name("oauth_states"))
    private val oauthStateAdmission = table(name("oauth_state_admission"))
    private val identities = table(name("login_identities"))
    private val linkCodes = table(name("provider_link_codes"))
    private val linkUser = field(name("link_user_id"), SQLDataType.UUID)
    private val linkSession = field(name("link_session_id"), SQLDataType.UUID)
    private val loginVerifiedAt = field(name("login_verified_at"), SQLDataType.INSTANT)
    private val loginProvider = field(name("login_provider"), SQLDataType.VARCHAR)
    private val revision = field(name("link_revision"), SQLDataType.BIGINT)
    private val primaryProvider = field(name("primary_provider"), SQLDataType.VARCHAR)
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
    private val provider = field(name("provider"), SQLDataType.VARCHAR)
    private val providerSubject = field(name("provider_subject"), SQLDataType.VARCHAR)
    private val nickname = field(name("nickname"), SQLDataType.VARCHAR)
    private val now = currentTimestamp().cast(SQLDataType.INSTANT)

    override fun profiles(ids: Set<UUID>): Map<UUID, AccountProfile> =
        if (ids.isEmpty()) {
            emptyMap()
        } else {
            dsl
                .select(id, nickname)
                .from(users)
                .where(id.`in`(ids))
                .fetch { AccountProfile(it[id]!!, it[nickname]!!) }
                .associateBy { it.id }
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
        dsl
            .deleteFrom(oauthStates)
            .where(linkUser.eq(userId).or(linkUser.isNull.and(deviceId.`in`(devices))))
            .execute()
        dsl.deleteFrom(linkCodes).where(this.userId.eq(userId)).execute()
        dsl.deleteFrom(identities).where(this.userId.eq(userId)).execute()
        dsl.deleteFrom(loginCodes).where(this.userId.eq(userId)).execute()
        dsl.deleteFrom(sessions).where(this.userId.eq(userId)).execute()
        dsl.deleteFrom(users).where(id.eq(userId)).execute()
    }

    override fun consumeLoginCode(hash: String): LoginGrant? {
        // Exchange, unlink and deletion lock the account before touching the one-time code.
        val owner =
            dsl
                .select(userId)
                .from(loginCodes)
                .where(codeHash.eq(hash), consumedAt.isNull, expiresAt.gt(now))
                .fetchOne(userId) ?: return null
        if (!lockExistingAccount(owner)) return null
        return dsl
            .update(loginCodes)
            .set(consumedAt, now)
            .where(userId.eq(owner), codeHash.eq(hash), consumedAt.isNull, expiresAt.gt(now))
            .returningResult(userId, deviceId, deviceName, loginProvider)
            .fetchOne { LoginGrant(it.value1()!!, it.value2()!!, it.value3()!!, it.value4()) }
    }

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
        verifiedAt: Instant?,
        loginProvider: String?,
    ) {
        dsl
            .insertInto(sessions)
            .columns(id, this.userId, this.deviceId, this.deviceName, this.tokenHash, expiresAt, loginVerifiedAt, this.loginProvider)
            .values(UUID.randomUUID(), userId, deviceId, deviceName, tokenHash, expires, verifiedAt, loginProvider)
            .execute()
    }

    override fun authenticate(hash: String): AuthenticatedDevice? =
        dsl
            .select(userId, id, deviceId, loginProvider)
            .from(sessions)
            .where(tokenHash.eq(hash).and(revokedAt.isNull).and(expiresAt.gt(now)))
            .fetchOne { AuthenticatedDevice(it.value1()!!, it.value2()!!, it.value3()!!, it.value4()) }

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
        dsl.deleteFrom(linkCodes).where(expiresAt.le(now)).execute()
    }

    override fun hasOAuthStateCapacity(maximum: Int): Boolean {
        val capacityThreshold =
            dsl
                .selectOne()
                .from(oauthStates)
                .limit(1)
                .offset(maximum - 1)
        return !dsl.fetchExists(capacityThreshold)
    }

    override fun insertOAuthState(
        provider: String,
        hash: String,
        deviceId: UUID,
        deviceName: String,
        callbackUri: String,
        expires: Instant,
        linkOwner: AuthenticatedDevice?,
    ) {
        val generation = linkOwner?.let { linkRevision(it.userId) } ?: 0L
        dsl
            .insertInto(oauthStates)
            .columns(this.provider, stateHash, this.deviceId, this.deviceName, this.callbackUri, expiresAt, linkUser, linkSession, revision)
            .values(provider, hash, deviceId, deviceName, callbackUri, expires, linkOwner?.userId, linkOwner?.sessionId, generation)
            .execute()
    }

    override fun consumeOAuthState(
        provider: String,
        hash: String,
    ): OAuthAttempt? =
        dsl
            .deleteFrom(oauthStates)
            .where(this.provider.eq(provider), stateHash.eq(hash), expiresAt.gt(now))
            .returningResult(deviceId, deviceName, callbackUri, linkUser, linkSession, revision)
            .fetchOne { row ->
                val device = row.value1()!!
                val principal = row.value4()?.let { AuthenticatedDevice(it, row.value5()!!, device) }
                OAuthAttempt(device, row.value2()!!, row.value3()!!, principal, row.value6()!!)
            }

    override fun linkRevision(owner: UUID): Long =
        dsl
            .select(revision)
            .from(users)
            .where(id.eq(owner))
            .fetchSingle(revision)!!

    override fun unlinkProvider(
        owner: UUID,
        provider: String,
        replacement: String,
    ) {
        val removed =
            dsl
                .deleteFrom(identities)
                .where(userId.eq(owner), this.provider.eq(provider))
                .execute()
        check(removed == 1)
        dsl
            .update(users)
            .set(primaryProvider, replacement)
            .set(revision, revision.plus(1L))
            .set(updatedAt, now)
            .where(id.eq(owner))
            .execute()
        val affected = userId.eq(owner).and(loginProvider.eq(provider).or(loginProvider.isNull))
        dsl
            .update(sessions)
            .set(revokedAt, now)
            .where(affected, revokedAt.isNull)
            .execute()
        dsl.deleteFrom(loginCodes).where(affected, consumedAt.isNull).execute()
        dsl.deleteFrom(linkCodes).where(userId.eq(owner)).execute()
        dsl.deleteFrom(oauthStates).where(linkUser.eq(owner)).execute()
    }

    override fun linkedProviders(userId: UUID): List<String> =
        dsl
            .select(provider)
            .from(identities)
            .where(this.userId.eq(userId))
            .orderBy(provider)
            .fetch(provider)
            .filterNotNull()

    override fun lockActiveSession(
        principal: AuthenticatedDevice,
        verifiedSince: Instant?,
    ): Boolean =
        dsl
            .select(id)
            .from(sessions)
            .where(id.eq(principal.sessionId), userId.eq(principal.userId), deviceId.eq(principal.deviceId))
            .and(revokedAt.isNull)
            .and(expiresAt.gt(now))
            .apply { if (verifiedSince != null) and(loginVerifiedAt.ge(verifiedSince)) }
            .forUpdate()
            .fetchOne() != null

    override fun insertLinkCode(
        principal: AuthenticatedDevice,
        provider: String,
        subject: String,
        hash: String,
        expires: Instant,
    ) {
        dsl
            .insertInto(linkCodes)
            .columns(userId, linkSession, this.provider, providerSubject, codeHash, expiresAt)
            .values(principal.userId, principal.sessionId, provider, subject, hash, expires)
            .execute()
    }

    override fun consumeLinkCode(
        principal: AuthenticatedDevice,
        provider: String,
        hash: String,
    ): String? =
        dsl
            .deleteFrom(linkCodes)
            .where(userId.eq(principal.userId), linkSession.eq(principal.sessionId), this.provider.eq(provider))
            .and(codeHash.eq(hash))
            .and(expiresAt.gt(now))
            .returningResult(providerSubject)
            .fetchOne(providerSubject)

    override fun attachIdentity(
        owner: UUID,
        provider: String,
        subject: String,
    ): Boolean =
        dsl
            .insertInto(identities)
            .columns(userId, this.provider, providerSubject)
            .values(owner, provider, subject)
            .onConflictDoNothing()
            .execute() == 1

    override fun upsertUser(
        provider: String,
        subject: String,
        displayName: String?,
    ): UUID? {
        // Reserve the unique identity first. Only the winner creates a game account in this transaction.
        val candidate = UUID.randomUUID()
        if (attachIdentity(candidate, provider, subject)) {
            dsl
                .insertInto(users)
                .columns(id, primaryProvider, nickname)
                .values(candidate, provider, displayName ?: "Trainer-${candidate.toString().take(8)}")
                .execute()
            return candidate
        }
        val identity = this.provider.eq(provider).and(providerSubject.eq(subject))
        val owner =
            dsl
                .select(userId)
                .from(identities)
                .where(identity)
                .fetchOne(userId) ?: return null
        // A concurrent unlink can commit while the callback waits for the account lock.
        if (!lockExistingAccount(owner) || !dsl.fetchExists(identities, identity.and(userId.eq(owner)))) return null
        if (displayName != null) {
            dsl
                .update(users)
                .set(nickname, displayName)
                .set(updatedAt, now)
                .where(id.eq(owner), primaryProvider.eq(provider))
                .execute()
        }
        return owner
    }

    override fun insertLoginCode(
        hash: String,
        userId: UUID,
        deviceId: UUID,
        deviceName: String,
        expires: Instant,
        loginProvider: String?,
    ) {
        dsl
            .insertInto(loginCodes)
            .columns(codeHash, this.userId, this.deviceId, this.deviceName, expiresAt, this.loginProvider)
            .values(hash, userId, deviceId, deviceName, expires, loginProvider)
            .execute()
    }
}
