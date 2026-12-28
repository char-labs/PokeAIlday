package com.pokeailday.identity

import com.pokeailday.identity.application.DeviceSessionService
import com.pokeailday.identity.application.TokenHash
import jakarta.servlet.FilterChain
import jakarta.servlet.http.HttpServletRequest
import jakarta.servlet.http.HttpServletResponse
import org.springframework.stereotype.Component
import org.springframework.web.filter.OncePerRequestFilter

@Component
class DeviceSessionFilter(
    private val service: DeviceSessionService,
) : OncePerRequestFilter() {
    override fun doFilterInternal(
        request: HttpServletRequest,
        response: HttpServletResponse,
        chain: FilterChain,
    ) {
        val token = request.getHeader("Authorization")?.takeIf { it.startsWith("Bearer ") }?.substring(7)
        if (!token.isNullOrBlank()) {
            val principal = service.authenticate(token)
            if (principal != null) {
                // The prefix is included in the stored token hash. Browser sessions cannot read game
                // saves, refresh into a native session, participate in trades or delete the account.
                if (token.startsWith("web.") && (request.method to request.requestURI) !in DASHBOARD_ROUTES) {
                    response.sendError(HttpServletResponse.SC_FORBIDDEN)
                    return
                }
                request.setAttribute(PRINCIPAL_ATTRIBUTE, principal)
            }
            if (principal == null && request.requestURI.startsWith("/v1/") &&
                request.requestURI !in PUBLIC_PATHS
            ) {
                response.sendError(HttpServletResponse.SC_UNAUTHORIZED)
                return
            }
        } else if (request.requestURI.startsWith("/v1/") && request.requestURI !in PUBLIC_PATHS) {
            response.sendError(HttpServletResponse.SC_UNAUTHORIZED)
            return
        }
        chain.doFilter(request, response)
    }

    companion object {
        const val PRINCIPAL_ATTRIBUTE = "pokeailday.authenticatedDevice"
        private val DASHBOARD_ROUTES =
            setOf(
                "GET" to "/v1/cloud/account",
                "GET" to "/v1/cloud/history",
                "GET" to "/v1/cloud/dashboard",
                "PUT" to "/v1/cloud/dashboard",
                "DELETE" to "/v1/auth/sessions",
            )
        private val PUBLIC_PATHS =
            setOf(
                "/v1/status",
                "/v1/app-updates/check",
                "/v1/game-policy",
                "/v1/store/catalog",
                "/v1/auth/attempts",
                "/v1/auth/google/start",
                "/v1/auth/google/callback",
                "/v1/auth/github/start",
                "/v1/auth/github/callback",
                "/v1/auth/session/exchange",
            )

        fun sha256(value: String): String = TokenHash.sha256(value)
    }
}
