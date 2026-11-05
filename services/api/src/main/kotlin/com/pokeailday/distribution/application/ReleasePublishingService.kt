package com.pokeailday.distribution.application

import com.pokeailday.distribution.domain.AppDistributionRepository
import com.pokeailday.distribution.domain.AppRelease
import com.pokeailday.distribution.domain.AppUpdatePolicy
import com.pokeailday.distribution.domain.SystemVersion
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import java.net.URI
import java.time.Instant
import java.util.Base64

/** Internal publishing use case only; deliberately no public write controller. */
@Service
class ReleasePublishingService(
    private val repository: AppDistributionRepository,
    private val properties: DistributionProperties,
) {
    @Transactional
    fun publish(release: AppRelease) {
        val uri = URI(release.artifactURL)
        require(uri.scheme == "https" && uri.host in properties.allowedArtifactHosts && uri.userInfo == null && uri.fragment == null)
        require(release.platform == "macos" && release.channel == "stable" && release.architecture in setOf("universal", "arm64", "x86_64"))
        require(
            release.buildNumber > 0 && release.artifactBytes > 0 && release.version.isNotBlank() &&
                release.status in setOf("draft", "published", "revoked"),
        )
        require(Regex("[0-9a-f]{64}").matches(release.sha256) && Base64.getDecoder().decode(release.edSignature).size == 64)
        SystemVersion.parse(release.minimumOSVersion)
        repository.save(release)
    }

    @Transactional
    fun policy(policy: AppUpdatePolicy) {
        require(policy.platform == "macos" && policy.channel == "stable" && policy.minimumSupportedBuild >= 0)
        if (policy.enforcementEnabled) {
            require(
                repository.releases(policy.platform, policy.channel).any {
                    it.status == "published" && !it.publishedAt.isAfter(Instant.now()) && it.buildNumber >= policy.minimumSupportedBuild
                },
            ) { "Publish a usable release before enabling a minimum build" }
        }
        repository.save(policy)
    }
}
