package com.pokeailday.platform.api.response

data class ServiceStatus(
    val service: String,
    val version: String,
    val revision: String,
)
