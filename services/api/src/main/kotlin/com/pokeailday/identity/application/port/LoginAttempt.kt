package com.pokeailday.identity.application.port

import java.util.UUID

data class LoginAttempt(
    val deviceId: UUID,
    val deviceName: String,
    val codeChallenge: String,
    val state: String,
    val linkProvider: String?,
    val linkSessionId: UUID?,
)
