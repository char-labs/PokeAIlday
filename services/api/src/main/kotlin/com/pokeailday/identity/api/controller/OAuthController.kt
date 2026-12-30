package com.pokeailday.identity.api.controller

import com.pokeailday.identity.application.OAuthService
import org.springframework.stereotype.Controller
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.servlet.view.RedirectView
import java.util.UUID

@Controller
@RequestMapping("/v1/auth/{provider}")
class OAuthController(
    private val service: OAuthService,
) {
    @GetMapping("/start")
    fun start(
        @PathVariable provider: String,
        @RequestParam deviceId: UUID,
        @RequestParam deviceName: String,
        @RequestParam(defaultValue = "pokeailday://auth/callback") callbackUri: String,
    ): RedirectView = RedirectView(service.start(provider, deviceId, deviceName, callbackUri))

    @GetMapping("/callback")
    fun callback(
        @PathVariable provider: String,
        @RequestParam(required = false) code: String?,
        @RequestParam(required = false) error: String?,
        @RequestParam state: String,
    ): RedirectView = RedirectView(service.callback(provider, if (error == null) code else null, state))
}
