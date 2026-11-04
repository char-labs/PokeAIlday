package com.pokeailday.gamesync.application

import com.pokeailday.gamesync.api.response.GameSaveResponse

sealed interface GameSaveWriteResult {
    data class Saved(
        val save: GameSaveResponse,
    ) : GameSaveWriteResult

    data class Conflict(
        val current: GameSaveResponse,
    ) : GameSaveWriteResult
}
