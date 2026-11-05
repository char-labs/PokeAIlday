package com.pokeailday.gamesync.api.controller

import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.GameCommandConflict
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.api.response.SaveConflictResponse
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.ExceptionHandler
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestAttribute
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController

@RestController
class GameCommandController(
    private val service: GameCommandService,
    private val catalog: WildCatalog,
    private val battleCatalog: BattleCatalog,
) {
    @ExceptionHandler(GameCommandConflict::class)
    fun conflict(error: GameCommandConflict): ResponseEntity<SaveConflictResponse> =
        ResponseEntity.status(409).body(SaveConflictResponse(current = error.current))

    @GetMapping("/v1/store/catalog")
    fun catalog() = catalog.active()

    @GetMapping("/v1/battle/catalog")
    fun battleCatalog() = battleCatalog.active()

    @GetMapping("/v1/game/item-options")
    fun itemOptions(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @RequestParam item: String,
    ) = service.recoveryOptions(principal.userId, item)

    @PostMapping("/v1/game/commands")
    fun execute(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @RequestBody request: GameCommandRequest,
    ): GameSaveResponse = service.execute(principal.userId, request, principal.deviceId)
}
