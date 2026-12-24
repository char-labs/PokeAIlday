package com.pokeailday.identity.application.port

import java.util.UUID

data class ProviderFlow(
    val provider: String,
    val attempt: LoginAttempt?,
    val deviceId: UUID,
    val deviceName: String,
    val callbackUri: String,
    val nonce: String,
)
