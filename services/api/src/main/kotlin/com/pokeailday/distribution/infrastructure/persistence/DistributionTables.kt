package com.pokeailday.distribution.infrastructure.persistence

import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType

internal object DistributionTables {
    val releases = table(name("app_releases"))
    val policies = table(name("app_update_policies"))
    val id = field(name("id"), SQLDataType.UUID)
    val platform = field(name("platform"), SQLDataType.VARCHAR)
    val architecture = field(name("architecture"), SQLDataType.VARCHAR)
    val channel = field(name("channel"), SQLDataType.VARCHAR)
    val version = field(name("version"), SQLDataType.VARCHAR)
    val build = field(name("build_number"), SQLDataType.BIGINT)
    val minimumOS = field(name("minimum_os_version"), SQLDataType.VARCHAR)
    val url = field(name("artifact_url"), SQLDataType.VARCHAR)
    val bytes = field(name("artifact_bytes"), SQLDataType.BIGINT)
    val sha = field(name("sha256"), SQLDataType.VARCHAR)
    val signature = field(name("ed_signature"), SQLDataType.VARCHAR)
    val notes = field(name("release_notes"), SQLDataType.VARCHAR)
    val published = field(name("published_at"), SQLDataType.INSTANT)
    val status = field(name("status"), SQLDataType.VARCHAR)
    val minimumBuild = field(name("minimum_supported_build"), SQLDataType.BIGINT)
    val enforcement = field(name("enforcement_enabled"), SQLDataType.BOOLEAN)
    val rowVersion = field(name("row_version"), SQLDataType.BIGINT)
    val deleted = field(name("deleted_at"), SQLDataType.INSTANT)
}
