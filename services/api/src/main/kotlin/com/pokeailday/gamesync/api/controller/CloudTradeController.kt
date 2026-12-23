package com.pokeailday.gamesync.api.controller

import com.pokeailday.gamesync.api.request.CloudTradeRequest
import com.pokeailday.gamesync.application.CloudTradeService
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestAttribute
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController
import java.util.UUID

@RestController
@ConditionalOnProperty(name = ["pokeailday.cloud.trade-enabled"], havingValue = "true")
@RequestMapping("/v1/cloud/trades")
class CloudTradeController(
    private val service: CloudTradeService,
) {
    @GetMapping
    fun list(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ) = service.list(principal.userId)

    @GetMapping("/{id}")
    fun get(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @PathVariable id: UUID,
    ) = service.get(principal.userId, id)

    @PostMapping("/{id}")
    fun update(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @PathVariable id: UUID,
        @RequestBody request: CloudTradeRequest,
    ) = service.update(principal.userId, id, request)
}
