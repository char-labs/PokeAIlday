package com.pokeailday.gamesync.api.request
import java.util.UUID

data class DesktopActivityRequest(
    val eventId: UUID,
    val provider: String,
    val activeSeconds: Int,
    val epochId: String? = null,
)
