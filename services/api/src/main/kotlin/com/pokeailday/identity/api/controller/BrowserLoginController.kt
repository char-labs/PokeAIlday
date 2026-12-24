package com.pokeailday.identity.api.controller

import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import com.pokeailday.identity.api.request.LoginAttemptRequest
import com.pokeailday.identity.api.response.GitHubAuthorizationResponse
import com.pokeailday.identity.api.response.LoginAttemptResponse
import com.pokeailday.identity.application.BrowserLoginService
import org.springframework.stereotype.Controller
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestAttribute
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.ResponseBody
import org.springframework.web.servlet.view.RedirectView
import java.util.UUID

@Controller
@RequestMapping("/v1/auth")
class BrowserLoginController(
    private val service: BrowserLoginService,
) {
    @ResponseBody
    @PostMapping("/attempts")
    fun create(
        @RequestBody body: LoginAttemptRequest,
        @RequestAttribute(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE, required = false) device: AuthenticatedDevice?,
    ): LoginAttemptResponse = LoginAttemptResponse(service.create(body, device))

    @GetMapping("/{provider:google|github}/start", params = ["attempt"])
    fun start(
        @PathVariable provider: String,
        @RequestParam attempt: String,
    ): RedirectView = RedirectView(service.start(provider, attempt))

    @ResponseBody
    @GetMapping("/google/start", params = ["format=json", "!attempt"])
    fun webStart(
        @RequestParam deviceId: UUID,
        @RequestParam deviceName: String,
        @RequestParam callbackUri: String,
    ): GitHubAuthorizationResponse = GitHubAuthorizationResponse(service.startWeb(deviceId, deviceName, callbackUri))

    @GetMapping("/google/callback")
    fun googleCallback(
        @RequestParam state: String,
        @RequestParam(required = false) code: String?,
    ): RedirectView = RedirectView(service.callback("google", state, code))
}
