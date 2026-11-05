package com.pokeailday.distribution.api.response

data class AppUpdateResponse(
    val decision: String,
    val currentBuild: Long,
    val minimumSupportedBuild: Long,
    val policyVersion: Long,
    val targetRelease: AppReleaseResponse?,
    val reason: String? = null,
)
