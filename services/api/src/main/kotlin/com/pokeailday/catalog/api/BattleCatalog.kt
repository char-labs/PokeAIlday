package com.pokeailday.catalog.api

interface BattleCatalog {
    fun active(): PublishedBattleCatalog

    fun get(version: String): PublishedBattleCatalog

    companion object {
        const val CLOUD_VERSION = "cloud-pvp-v1"
    }
}
