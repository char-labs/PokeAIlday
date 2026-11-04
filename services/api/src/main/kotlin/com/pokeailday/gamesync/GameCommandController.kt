package com.pokeailday.gamesync

import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import org.springframework.web.bind.annotation.*
import java.util.UUID
import org.springframework.http.ResponseEntity

data class GameCommandRequest(val commandId: UUID, val expectedVersion: Long, val action: String, val item: String? = null, val pokemonId: UUID? = null, val moveSlot: Int? = null)
class GameCommandConflict(val current: GameSaveResponse) : RuntimeException()

@RestController
class GameCommandController(private val service: GameCommandService, private val catalog: WildCatalog) {
    @ExceptionHandler(GameCommandConflict::class)
    fun conflict(error: GameCommandConflict): ResponseEntity<SaveConflictResponse> =
        ResponseEntity.status(409).body(SaveConflictResponse(current = error.current))
    @GetMapping("/v1/store/catalog")
    fun catalog() = catalog.active()

    @GetMapping("/v1/game/item-options")
    fun itemOptions(@RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
                    @RequestParam item: String) = service.recoveryOptions(principal.userId, item)

    @PostMapping("/v1/game/commands")
    fun execute(@RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
                @RequestBody request: GameCommandRequest): GameSaveResponse = service.execute(principal.userId, request)
}
