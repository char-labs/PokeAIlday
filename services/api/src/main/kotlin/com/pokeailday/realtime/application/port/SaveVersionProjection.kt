package com.pokeailday.realtime.application.port

import com.pokeailday.gamesync.api.event.GameSaveChanged

interface SaveVersionProjection {
    fun advance(event: GameSaveChanged)
}
