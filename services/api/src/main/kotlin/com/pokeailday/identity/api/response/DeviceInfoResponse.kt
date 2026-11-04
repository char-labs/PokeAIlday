package com.pokeailday.identity.api.response

import java.time.Instant
import java.util.UUID

data class DeviceInfoResponse(
    val deviceId: UUID,
    val deviceName: String,
    val createdAt: Instant,
    val lastSeenAt: Instant,
)
