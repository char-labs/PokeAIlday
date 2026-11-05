package com.pokeailday.distribution.domain

import java.util.UUID

data class AppUpdatePolicy(
    val id: UUID,
    val platform: String,
    val channel: String,
    val minimumSupportedBuild: Long,
    val enforcementEnabled: Boolean,
    val version: Long = 1,
)
