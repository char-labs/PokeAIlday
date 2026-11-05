package com.pokeailday.gamesync.api.request

import java.util.UUID

data class PvpActionRequest(
    val commandId: UUID,
    val turn: Int,
    val kind: String,
    val moveSlot: Int? = null,
    val item: String? = null,
)
