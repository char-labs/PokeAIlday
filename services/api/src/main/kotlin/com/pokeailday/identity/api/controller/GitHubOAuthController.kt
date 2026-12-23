package com.pokeailday.identity.api.controller

import com.pokeailday.identity.api.response.GitHubAuthorizationResponse
import com.pokeailday.identity.application.GitHubOAuthService
import org.springframework.stereotype.Controller
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.ResponseBody
import org.springframework.web.servlet.view.RedirectView
import java.util.UUID

@Controller
@RequestMapping("/v1/auth/github")
class GitHubOAuthController(
    private val service: GitHubOAuthService,
) {
    @GetMapping("/start")
    fun start(
        @RequestParam deviceId: UUID,
        @RequestParam deviceName: String,
        @RequestParam(defaultValue = "pokeailday://auth/callback") callbackUri: String,
    ): RedirectView = RedirectView(service.start(deviceId, deviceName, callbackUri))

    @ResponseBody
    @GetMapping("/start", params = ["format=json"])
    fun webStart(
        @RequestParam deviceId: UUID,
        @RequestParam deviceName: String,
        @RequestParam callbackUri: String,
    ): GitHubAuthorizationResponse = GitHubAuthorizationResponse(service.start(deviceId, deviceName, callbackUri, browserOnly = true))

    @GetMapping("/callback")
    fun callback(
        @RequestParam code: String,
        @RequestParam state: String,
    ): RedirectView = RedirectView(service.callback(code, state))
}
