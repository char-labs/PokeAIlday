package com.pokeailday.distribution.infrastructure.persistence

import com.pokeailday.platform.persistence.BaseEntity
import jakarta.persistence.Column
import jakarta.persistence.Entity
import jakarta.persistence.Id
import jakarta.persistence.Table
import jakarta.persistence.Version
import java.time.Instant
import java.util.UUID

@Entity
@Table(name = "app_releases")
class AppReleaseEntity(
    @Id var id: UUID = UUID.randomUUID(),
    @Column(name = "platform") var platform: String = "macos",
    @Column(name = "architecture") var architecture: String = "universal",
    @Column(name = "channel") var channel: String = "stable",
    @Column(name = "version") var version: String = "",
    @Column(name = "build_number") var buildNumber: Long = 1,
    @Column(name = "minimum_os_version") var minimumOSVersion: String = "14.0.0",
    @Column(name = "artifact_url") var artifactURL: String = "",
    @Column(name = "artifact_bytes") var artifactBytes: Long = 1,
    @Column(name = "sha256") var sha256: String = "",
    @Column(name = "ed_signature") var edSignature: String = "",
    @Column(name = "release_notes") var releaseNotes: String = "",
    @Column(name = "published_at") var publishedAt: Instant = Instant.EPOCH,
    @Column(name = "status") var status: String = "draft",
    @Version @Column(name = "row_version") var rowVersion: Long? = null,
) : BaseEntity()
