package com.pokeailday.matchmaking.api.controller
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import com.pokeailday.matchmaking.api.request.RespondInvitationRequest
import com.pokeailday.matchmaking.api.request.SendInvitationRequest
import com.pokeailday.matchmaking.api.response.BattleInvitationResponse
import com.pokeailday.matchmaking.api.response.InvitationInboxResponse
import com.pokeailday.matchmaking.application.BattleInvitationService
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestAttribute
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController
import java.util.UUID

@RestController
@RequestMapping("/v1/battle-invitations")
class BattleInvitationController(
    private val service: BattleInvitationService,
) {
    @GetMapping
    fun inbox(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ): InvitationInboxResponse = service.inbox(principal.userId)

    @PostMapping
    fun send(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @RequestBody body: SendInvitationRequest,
    ): BattleInvitationResponse = service.send(principal.userId, body.recipientId, body.requestId)

    @PostMapping("/{id}/response")
    fun respond(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @PathVariable id: UUID,
        @RequestBody body: RespondInvitationRequest,
    ): BattleInvitationResponse = service.respond(principal.userId, id, body.status)
}
