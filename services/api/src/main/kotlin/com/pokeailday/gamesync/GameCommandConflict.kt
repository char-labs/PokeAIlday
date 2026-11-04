package com.pokeailday.gamesync

import com.pokeailday.gamesync.api.response.GameSaveResponse

class GameCommandConflict(
    val current: GameSaveResponse,
) : RuntimeException()
