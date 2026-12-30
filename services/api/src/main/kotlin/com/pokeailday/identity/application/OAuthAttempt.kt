package com.pokeailday.identity.application

import com.pokeailday.identity.AuthenticatedDevice
import java.util.UUID

data class OAuthAttempt(
    val deviceId: UUID,
    val deviceName: String,
    val callbackUri: String,
    val linkOwner: AuthenticatedDevice? = null,
    val linkRevision: Long = 0,
)
