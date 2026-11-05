package com.pokeailday.distribution.domain

interface AppDistributionRepository {
    fun releases(
        platform: String,
        channel: String,
    ): List<AppRelease>

    fun policy(
        platform: String,
        channel: String,
    ): AppUpdatePolicy?

    fun save(release: AppRelease)

    fun save(policy: AppUpdatePolicy)
}
