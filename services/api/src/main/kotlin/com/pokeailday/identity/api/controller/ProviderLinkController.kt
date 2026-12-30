package com.pokeailday.identity.api.controller

import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import com.pokeailday.identity.api.request.ConfirmLinkRequest
import com.pokeailday.identity.api.response.LinkStartResponse
import com.pokeailday.identity.application.OAuthService
import org.springframework.http.CacheControl
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.DeleteMapping
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestAttribute
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController

@RestController
@RequestMapping("/v1/auth")
class ProviderLinkController(
    private val service: OAuthService,
) {
    @GetMapping("/providers")
    fun providers(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ): List<String> = service.linkedProviders(principal)

    @DeleteMapping("/providers/{provider}")
    fun unlink(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @PathVariable provider: String,
    ): ResponseEntity<Void> {
        service.unlink(provider, principal)
        return ResponseEntity.noContent().build()
    }

    @PostMapping("/{provider}/link/start")
    fun start(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @PathVariable provider: String,
    ): ResponseEntity<LinkStartResponse> =
        ResponseEntity
            .ok()
            .cacheControl(CacheControl.noStore())
            .body(LinkStartResponse(service.startLink(provider, principal)))

    @PostMapping("/{provider}/link/confirm")
    fun confirm(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @PathVariable provider: String,
        @RequestBody request: ConfirmLinkRequest,
    ): ResponseEntity<Void> {
        service.confirmLink(provider, principal, request.linkCode)
        return ResponseEntity.noContent().build()
    }
}
