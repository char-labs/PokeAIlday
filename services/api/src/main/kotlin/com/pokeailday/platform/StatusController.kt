package com.pokeailday.platform

import org.springframework.beans.factory.annotation.Value
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController

@RestController
@RequestMapping("/v1")
class StatusController(
    @Value("\${info.build.version:0.1.0-SNAPSHOT}") private val version: String,
    @Value("\${info.build.revision:dev}") private val revision: String,
) {
    @GetMapping("/status")
    fun status() = ServiceStatus(
        service = "pokeailday-api",
        version = version,
        revision = revision,
    )
}

data class ServiceStatus(
    val service: String,
    val version: String,
    val revision: String,
)
