package com.pokeailday.identity

import java.util.UUID

data class AuthenticatedDevice(
    val userId: UUID,
    val sessionId: UUID,
    val deviceId: UUID,
    val loginProvider: String? = null,
)
