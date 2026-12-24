package com.pokeailday.identity.api.request

import java.util.UUID

data class ExchangeRequest(
    val code: String,
    val deviceId: UUID? = null,
    val codeVerifier: String? = null,
)
