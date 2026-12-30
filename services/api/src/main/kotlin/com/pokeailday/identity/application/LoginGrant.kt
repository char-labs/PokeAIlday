package com.pokeailday.identity.application

import java.util.UUID

data class LoginGrant(
    val userId: UUID,
    val deviceId: UUID,
    val deviceName: String,
    val provider: String?,
)
