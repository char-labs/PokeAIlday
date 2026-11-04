package com.pokeailday.catalog.api

interface BattleCatalog {
    fun active(): PublishedBattleCatalog

    fun get(version: String): PublishedBattleCatalog
}
