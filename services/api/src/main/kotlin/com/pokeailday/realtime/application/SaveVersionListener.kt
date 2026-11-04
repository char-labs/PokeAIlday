package com.pokeailday.realtime.application

import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.realtime.application.port.SaveVersionProjection
import org.springframework.modulith.events.ApplicationModuleListener
import org.springframework.stereotype.Component

@Component
class SaveVersionListener(
    private val projection: SaveVersionProjection,
) {
    @ApplicationModuleListener
    fun on(event: GameSaveChanged) {
        projection.advance(event)
    }
}
