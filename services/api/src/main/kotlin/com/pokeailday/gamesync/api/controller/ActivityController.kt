package com.pokeailday.gamesync.api.controller

import com.pokeailday.gamesync.api.request.ActivityBatchRequest
import com.pokeailday.gamesync.api.request.DesktopActivityRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.application.ActivityService
import com.pokeailday.gamesync.application.DesktopActivityService
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestAttribute
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController

@RestController
@RequestMapping("/v1/game/activity")
class ActivityController(
    private val activity: ActivityService,
    private val desktop: DesktopActivityService,
) {
    @PostMapping("/desktop")
    fun desktop(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @RequestBody request: DesktopActivityRequest,
    ): GameSaveResponse = desktop.submit(principal.userId, principal.deviceId, request)

    @PostMapping("/activate")
    fun activate(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ): GameSaveResponse = activity.activate(principal.userId)

    @PostMapping
    fun submit(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @RequestBody request: ActivityBatchRequest,
    ): GameSaveResponse = activity.submit(principal.userId, request)
}
