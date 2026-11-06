package com.pokeailday.gamesync.application

import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.domain.activity.EncounterProgressPolicy
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import org.springframework.stereotype.Service
import java.time.Instant

@Service
class EncounterActivityService(
    private val catalog: WildCatalog,
    private val commands: GameCommandService,
) {
    fun apply(
        state: GameSaveState,
        credits: Long = 0,
        seconds: Int = 0,
        epoch: String?,
    ) {
        val now = (Instant.now().epochSecond - 978307200L).toDouble()
        if (EncounterProgressPolicy.advance(state, catalog.active(), credits, seconds, epoch, now)) commands.createEncounter(state)
    }
}
