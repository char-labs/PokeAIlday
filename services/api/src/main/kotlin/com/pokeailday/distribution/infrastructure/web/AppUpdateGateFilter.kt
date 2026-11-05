package com.pokeailday.distribution.infrastructure.web

import com.pokeailday.distribution.api.response.AppUpdateResponse
import com.pokeailday.distribution.application.AppUpdateService
import jakarta.servlet.FilterChain
import jakarta.servlet.http.HttpServletRequest
import jakarta.servlet.http.HttpServletResponse
import org.springframework.core.Ordered
import org.springframework.core.annotation.Order
import org.springframework.stereotype.Component
import org.springframework.web.filter.OncePerRequestFilter
import tools.jackson.databind.ObjectMapper

@Component
@Order(Ordered.HIGHEST_PRECEDENCE + 20)
class AppUpdateGateFilter(
    private val service: AppUpdateService,
    private val mapper: ObjectMapper,
) : OncePerRequestFilter() {
    override fun shouldNotFilter(request: HttpServletRequest): Boolean =
        !(
            (request.method == "PUT" && request.requestURI == "/v1/game-save") ||
                (
                    request.method == "POST" && (
                        request.requestURI == "/v1/game/commands" ||
                            request.requestURI == "/v1/battle-invitations" ||
                            request.requestURI.startsWith("/v1/battle-invitations/") ||
                            request.requestURI == "/v1/game/activity" || request.requestURI == "/v1/game/activity/activate"
                    )
                )
        )

    override fun doFilterInternal(
        request: HttpServletRequest,
        response: HttpServletResponse,
        chain: FilterChain,
    ) {
        val minimum = service.enforcedMinimum()
        if (minimum == 0L) {
            chain.doFilter(request, response)
            return
        }
        val platform = request.getHeader("X-PokeAIlday-Platform")
        val build = request.getHeader("X-PokeAIlday-Build")?.toLongOrNull() ?: 0
        if (platform == "macos" && build >= minimum) {
            chain.doFilter(request, response)
            return
        }
        val result =
            try {
                require(build > 0 && platform == "macos")
                service.check(
                    platform ?: "macos",
                    request.getHeader("X-PokeAIlday-OS-Version") ?: "0",
                    request.getHeader("X-PokeAIlday-Architecture") ?: "unknown",
                    maxOf(1, build),
                    "stable",
                )
            } catch (_: IllegalArgumentException) {
                AppUpdateResponse("required", build, minimum, 0, null, "지원되는 앱 버전으로 업데이트해 주세요.")
            }
        response.status = 426
        response.contentType = "application/json"
        response.characterEncoding = "UTF-8"
        response.writer.write(mapper.writeValueAsString(result))
    }
}
