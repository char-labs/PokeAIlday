package com.pokeailday.realtime.application

import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.identity.AccountDirectory
import com.pokeailday.realtime.application.port.SaveVersionProjection
import org.springframework.modulith.events.ApplicationModuleListener
import org.springframework.stereotype.Component

@Component
class SaveVersionListener(
    private val projection: SaveVersionProjection,
    private val accounts: AccountDirectory,
) {
    @ApplicationModuleListener
    fun on(event: GameSaveChanged) {
        if (accounts.lockExistingAccount(event.ownerId)) {
            projection.advance(event)
        }
    }
}
