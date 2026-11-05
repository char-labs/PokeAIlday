package com.pokeailday.gamesync.api.request

import java.util.UUID

data class ActivityRangeRequest(
    val eventId: UUID,
    val sourceKey: String,
    val startCredit: Long,
    val endCredit: Long,
)
