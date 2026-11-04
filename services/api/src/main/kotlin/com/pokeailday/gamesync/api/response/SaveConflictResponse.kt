package com.pokeailday.gamesync.api.response

data class SaveConflictResponse(
    val code: String = "STALE_STATE_VERSION",
    val current: GameSaveResponse,
)
