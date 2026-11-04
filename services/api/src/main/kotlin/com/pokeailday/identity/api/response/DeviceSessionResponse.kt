package com.pokeailday.identity.api.response

import java.time.Instant
import java.util.UUID

data class DeviceSessionResponse(
    val token: String,
    val expiresAt: Instant,
    val userId: UUID,
)
