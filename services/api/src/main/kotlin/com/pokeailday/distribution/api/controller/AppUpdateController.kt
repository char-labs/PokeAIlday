package com.pokeailday.distribution.api.controller

import com.pokeailday.distribution.api.response.AppUpdateResponse
import com.pokeailday.distribution.application.AppUpdateService
import org.springframework.http.HttpStatus
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController
import org.springframework.web.server.ResponseStatusException

@RestController
class AppUpdateController(
    private val service: AppUpdateService,
) {
    @GetMapping("/v1/app-updates/check")
    fun check(
        @RequestParam platform: String,
        @RequestParam osVersion: String,
        @RequestParam architecture: String,
        @RequestParam buildNumber: Long,
        @RequestParam(defaultValue = "stable") channel: String,
    ): AppUpdateResponse =
        try {
            service.check(platform, osVersion, architecture, buildNumber, channel)
        } catch (error: IllegalArgumentException) {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid update identity", error)
        }
}
