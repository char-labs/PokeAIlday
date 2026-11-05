package com.pokeailday.gamesync.api.controller

import com.pokeailday.gamesync.api.request.PvpActionRequest
import com.pokeailday.gamesync.application.PvpBattleService
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestAttribute
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController
import java.util.UUID

@RestController
class PvpBattleController(
    private val service: PvpBattleService,
) {
    @GetMapping("/v1/pvp/current")
    fun current(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ): ResponseEntity<*> = service.latest(principal.userId)?.let { ResponseEntity.ok(it) } ?: ResponseEntity.noContent().build<Void>()

    @GetMapping("/v1/pvp/{id}")
    fun get(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @PathVariable id: UUID,
        @RequestParam(required = false) after: Int?,
    ) = service.get(principal.userId, id, after)

    @PostMapping("/v1/pvp/{id}/actions")
    fun submit(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @PathVariable id: UUID,
        @RequestBody request: PvpActionRequest,
    ) = service.submit(principal.userId, id, request)
}
