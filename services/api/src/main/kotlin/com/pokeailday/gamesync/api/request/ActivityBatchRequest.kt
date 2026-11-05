package com.pokeailday.gamesync.api.request

import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls
import java.util.UUID

data class ActivityBatchRequest(
    val batchId: UUID,
    val epochId: String? = null,
    @param:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    val activities: List<ActivityRangeRequest>,
)
