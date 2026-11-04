package com.pokeailday.platform.api.controller

import com.pokeailday.platform.BuildProperties
import com.pokeailday.platform.api.response.ServiceStatus
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController

@RestController
@RequestMapping("/v1")
class StatusController(
    private val properties: BuildProperties,
) {
    @GetMapping("/status")
    fun status() =
        ServiceStatus(
            service = "pokeailday-api",
            version = properties.version,
            revision = properties.revision,
        )
}
