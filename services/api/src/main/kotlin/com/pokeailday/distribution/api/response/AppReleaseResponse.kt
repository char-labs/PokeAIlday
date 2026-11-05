package com.pokeailday.distribution.api.response

import java.util.UUID

data class AppReleaseResponse(
    val id: UUID,
    val version: String,
    val buildNumber: Long,
    val minimumOSVersion: String,
    val architecture: String,
    val artifactURL: String,
    val artifactBytes: Long,
    val sha256: String,
    val edSignature: String,
    val releaseNotes: String,
)
