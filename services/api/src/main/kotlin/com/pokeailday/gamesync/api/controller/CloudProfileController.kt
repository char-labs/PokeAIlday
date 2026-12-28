package com.pokeailday.gamesync.api.controller

import com.pokeailday.gamesync.api.request.CloudSaveRequest
import com.pokeailday.gamesync.api.request.DashboardRequest
import com.pokeailday.gamesync.api.response.CloudSaveResponse
import com.pokeailday.gamesync.application.CloudProfileService
import com.pokeailday.gamesync.application.CloudWriteResult
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import org.springframework.http.HttpStatus
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PutMapping
import org.springframework.web.bind.annotation.RequestAttribute
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController

@RestController
@RequestMapping("/v1/cloud")
class CloudProfileController(
    private val service: CloudProfileService,
) {
    @GetMapping("/account")
    fun account(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ) = service.account(principal.userId)

    @GetMapping("/save")
    fun read(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @RequestParam(required = false) version: Long?,
    ) = service.read(principal.userId, version)

    @PutMapping("/save")
    fun write(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @RequestBody request: CloudSaveRequest,
    ): ResponseEntity<CloudSaveResponse> =
        when (val result = service.put(principal.userId, request)) {
            is CloudWriteResult.Conflict -> ResponseEntity.status(HttpStatus.CONFLICT).body(result.current)
            is CloudWriteResult.Saved -> ResponseEntity.ok(result.save)
        }

    @GetMapping("/history")
    fun history(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ) = service.history(principal.userId)

    @GetMapping("/dashboard")
    fun dashboard(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ) = service.dashboard(principal.userId)

    @PutMapping("/dashboard")
    fun update(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @RequestBody request: DashboardRequest,
    ) = service.updateDashboard(principal.userId, request)
}
