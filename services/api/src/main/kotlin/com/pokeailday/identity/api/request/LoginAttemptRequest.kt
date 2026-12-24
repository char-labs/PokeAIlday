package com.pokeailday.identity.api.request

import java.util.UUID

data class LoginAttemptRequest(
    val deviceId: UUID,
    val deviceName: String,
    val codeChallenge: String,
    val state: String,
    val linkProvider: String? = null,
)
