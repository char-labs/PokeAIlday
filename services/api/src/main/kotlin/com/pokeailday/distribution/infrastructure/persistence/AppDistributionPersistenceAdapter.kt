package com.pokeailday.distribution.infrastructure.persistence

import com.pokeailday.distribution.domain.AppDistributionRepository
import com.pokeailday.distribution.domain.AppRelease
import com.pokeailday.distribution.domain.AppUpdatePolicy
import org.jooq.DSLContext
import org.springframework.stereotype.Repository
import java.time.Instant

@Repository
class AppDistributionPersistenceAdapter(
    private val dsl: DSLContext,
    private val releases: AppReleaseJpaRepository,
    private val policies: AppUpdatePolicyJpaRepository,
) : AppDistributionRepository {
    override fun releases(
        platform: String,
        channel: String,
    ): List<AppRelease> {
        val t = DistributionTables
        return dsl
            .select(
                t.id,
                t.platform,
                t.architecture,
                t.channel,
                t.version,
                t.build,
                t.minimumOS,
                t.url,
                t.bytes,
                t.sha,
                t.signature,
                t.notes,
                t.published,
                t.status,
            ).from(t.releases)
            .where(
                t.platform
                    .eq(platform)
                    .and(t.channel.eq(channel))
                    .and(t.deleted.isNull),
            ).fetch()
            .map { r ->
                AppRelease(
                    r[t.id]!!,
                    r[t.platform]!!,
                    r[t.architecture]!!,
                    r[t.channel]!!,
                    r[t.version]!!,
                    r[t.build]!!,
                    r[t.minimumOS]!!,
                    r[t.url]!!,
                    r[t.bytes]!!,
                    r[t.sha]!!,
                    r[t.signature]!!,
                    r[t.notes]!!,
                    r[t.published]!!,
                    r[t.status]!!,
                )
            }
    }

    override fun policy(
        platform: String,
        channel: String,
    ): AppUpdatePolicy? {
        val t = DistributionTables
        return dsl
            .select(t.id, t.platform, t.channel, t.minimumBuild, t.enforcement, t.rowVersion)
            .from(t.policies)
            .where(
                t.platform
                    .eq(platform)
                    .and(t.channel.eq(channel))
                    .and(t.deleted.isNull),
            ).fetchOne()
            ?.let {
                AppUpdatePolicy(
                    it[t.id]!!,
                    it[t.platform]!!,
                    it[t.channel]!!,
                    it[t.minimumBuild]!!,
                    it[t.enforcement]!!,
                    (it[t.rowVersion] ?: 0) + 1,
                )
            }
    }

    override fun save(release: AppRelease) {
        val entity = releases.findById(release.id).orElseGet { AppReleaseEntity(id = release.id) }
        entity.platform = release.platform
        entity.architecture = release.architecture
        entity.channel = release.channel
        entity.version = release.version
        entity.buildNumber = release.buildNumber
        entity.minimumOSVersion = release.minimumOSVersion
        entity.artifactURL = release.artifactURL
        entity.artifactBytes = release.artifactBytes
        entity.sha256 = release.sha256
        entity.edSignature = release.edSignature
        entity.releaseNotes = release.releaseNotes
        entity.publishedAt = release.publishedAt
        entity.status = release.status
        entity.prepareUpdateTimestamp(Instant.now())
        releases.save(entity)
    }

    override fun save(policy: AppUpdatePolicy) {
        val entity = policies.findById(policy.id).orElseGet { AppUpdatePolicyEntity(id = policy.id) }
        entity.platform = policy.platform
        entity.channel = policy.channel
        entity.minimumSupportedBuild = policy.minimumSupportedBuild
        entity.enforcementEnabled = policy.enforcementEnabled
        entity.prepareUpdateTimestamp(Instant.now())
        policies.save(entity)
    }
}
