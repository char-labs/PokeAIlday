package com.pokeailday.distribution.domain

import java.time.Instant
import java.util.UUID

data class AppRelease(
    val id: UUID,
    val platform: String,
    val architecture: String,
    val channel: String,
    val version: String,
    val buildNumber: Long,
    val minimumOSVersion: String,
    val artifactURL: String,
    val artifactBytes: Long,
    val sha256: String,
    val edSignature: String,
    val releaseNotes: String,
    val publishedAt: Instant,
    val status: String = "published",
)
