package com.pokeailday.distribution.application

import com.pokeailday.distribution.api.AppUpdateQuery
import com.pokeailday.distribution.api.response.AppReleaseResponse
import com.pokeailday.distribution.api.response.AppUpdateResponse
import com.pokeailday.distribution.domain.AppDistributionRepository
import com.pokeailday.distribution.domain.SystemVersion
import org.springframework.stereotype.Service
import java.time.Instant

@Service
class AppUpdateService(
    private val repository: AppDistributionRepository,
) : AppUpdateQuery {
    override fun check(
        platform: String,
        osVersion: String,
        architecture: String,
        build: Long,
        channel: String,
    ): AppUpdateResponse {
        require(platform == "macos" && channel == "stable" && architecture in setOf("arm64", "x86_64") && build > 0)
        val os = SystemVersion.parse(osVersion)
        val policy = repository.policy(platform, channel)
        val required = policy?.enforcementEnabled == true && build < policy.minimumSupportedBuild
        val target =
            repository
                .releases(platform, channel)
                .filter {
                    it.status == "published" && !it.publishedAt.isAfter(Instant.now()) && it.buildNumber > build &&
                        (it.architecture == "universal" || it.architecture == architecture) &&
                        SystemVersion.parse(it.minimumOSVersion) <= os && (!required || it.buildNumber >= policy!!.minimumSupportedBuild)
                }.maxByOrNull { it.buildNumber }
        return AppUpdateResponse(
            if (required) {
                if (target == null) "osUnsupported" else "required"
            } else if (target == null) {
                "upToDate"
            } else {
                "optional"
            },
            build,
            policy?.minimumSupportedBuild ?: 0,
            policy?.version ?: 0,
            target?.let {
                AppReleaseResponse(
                    it.id,
                    it.version,
                    it.buildNumber,
                    it.minimumOSVersion,
                    it.architecture,
                    it.artifactURL,
                    it.artifactBytes,
                    it.sha256,
                    it.edSignature,
                    it.releaseNotes,
                )
            },
            if (required && target == null) "현재 OS 또는 아키텍처에 설치 가능한 지원 버전이 없습니다." else null,
        )
    }

    fun enforcedMinimum(): Long = repository.policy("macos", "stable")?.takeIf { it.enforcementEnabled }?.minimumSupportedBuild ?: 0
}
