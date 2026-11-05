package com.pokeailday.gamesync.domain.pvp

import com.pokeailday.gamesync.api.request.PvpActionRequest
import java.util.UUID

data class PvpCommand(
    val owner: UUID,
    val request: PvpActionRequest,
)
