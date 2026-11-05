package com.pokeailday.distribution.infrastructure.persistence

import com.pokeailday.platform.persistence.BaseEntity
import jakarta.persistence.Column
import jakarta.persistence.Entity
import jakarta.persistence.Id
import jakarta.persistence.Table
import jakarta.persistence.Version
import java.util.UUID

@Entity
@Table(name = "app_update_policies")
class AppUpdatePolicyEntity(
    @Id var id: UUID = UUID.randomUUID(),
    @Column(name = "platform") var platform: String = "macos",
    @Column(name = "channel") var channel: String = "stable",
    @Column(name = "minimum_supported_build") var minimumSupportedBuild: Long = 0,
    @Column(name = "enforcement_enabled") var enforcementEnabled: Boolean = false,
    @Version @Column(name = "row_version") var rowVersion: Long? = null,
) : BaseEntity()
