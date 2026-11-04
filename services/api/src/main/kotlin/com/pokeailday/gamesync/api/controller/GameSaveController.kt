package com.pokeailday.gamesync.api.controller

import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.api.response.SaveConflictResponse
import com.pokeailday.gamesync.application.GameSaveApplicationService
import com.pokeailday.gamesync.application.GameSaveWriteResult
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import org.springframework.http.HttpStatus
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PutMapping
import org.springframework.web.bind.annotation.RequestAttribute
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController
import org.springframework.web.server.ResponseStatusException

@RestController
@RequestMapping("/v1/game-save")
class GameSaveController(
    private val service: GameSaveApplicationService,
) {
    @GetMapping
    fun get(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ): GameSaveResponse = service.get(principal.userId) ?: throw ResponseStatusException(HttpStatus.NOT_FOUND, "No game save exists")

    @PutMapping
    fun put(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @RequestBody request: SaveWriteRequest,
    ): ResponseEntity<Any> =
        when (val result = service.put(principal.userId, request)) {
            is GameSaveWriteResult.Conflict -> {
                ResponseEntity
                    .status(
                        HttpStatus.CONFLICT,
                    ).body(SaveConflictResponse(current = result.current))
            }

            is GameSaveWriteResult.Saved -> {
                ResponseEntity.ok(result.save)
            }
        }
}
