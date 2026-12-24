package com.pokeailday.identity.api.controller

import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import com.pokeailday.identity.api.request.ExchangeRequest
import com.pokeailday.identity.api.response.DeviceInfoResponse
import com.pokeailday.identity.api.response.DeviceSessionResponse
import com.pokeailday.identity.application.AccountDeletionService
import com.pokeailday.identity.application.BrowserLoginService
import com.pokeailday.identity.application.DeviceSessionService
import jakarta.servlet.http.HttpServletRequest
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.DeleteMapping
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestAttribute
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController
import java.util.UUID

@RestController
@RequestMapping("/v1/auth")
class DeviceSessionController(
    private val service: DeviceSessionService,
    private val accounts: AccountDeletionService,
    private val login: BrowserLoginService,
) {
    @DeleteMapping("/account")
    fun deleteAccount(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ): ResponseEntity<Void> {
        accounts.delete(principal)
        return ResponseEntity.noContent().build()
    }

    @PostMapping("/session/exchange")
    fun exchange(
        @RequestBody body: ExchangeRequest,
    ): DeviceSessionResponse = login.exchange(body)

    @PostMapping("/session/refresh")
    fun refresh(
        request: HttpServletRequest,
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ): DeviceSessionResponse = service.refresh(request.getHeader("Authorization")?.removePrefix("Bearer ") ?: "", principal)

    @GetMapping("/sessions")
    fun sessions(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ): List<DeviceInfoResponse> = service.sessions(principal)

    @DeleteMapping("/sessions")
    fun revoke(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
    ): ResponseEntity<Void> {
        service.revoke(principal)
        return ResponseEntity.noContent().build()
    }

    @DeleteMapping("/sessions/{deviceId}")
    fun revokeDevice(
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE) principal: AuthenticatedDevice,
        @PathVariable deviceId: UUID,
    ): ResponseEntity<Void> {
        service.revokeDevice(principal, deviceId)
        return ResponseEntity.noContent().build()
    }
}
