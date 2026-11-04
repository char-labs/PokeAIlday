package com.pokeailday.catalog.api

interface WildCatalog {
    fun active(): PublishedWildCatalog

    fun get(version: String): PublishedWildCatalog
}
