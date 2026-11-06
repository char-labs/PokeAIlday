package com.pokeailday.gamesync.domain.activity

import com.pokeailday.catalog.api.PublishedWildCatalog
import com.pokeailday.gamesync.domain.snapshot.GameSaveState

object EncounterProgressPolicy {
    fun advance(
        state: GameSaveState,
        catalog: PublishedWildCatalog,
        credits: Long,
        seconds: Int,
        epoch: String?,
        now: Double,
    ): Boolean {
        require(credits >= 0 && seconds >= 0)
        val rules = catalog.rules
        state.encounterXP = state.encounterXP.coerceIn(0, rules.encounterXP)
        if (state.encounterProgressVersion != catalog.version) {
            state.encounterProgressVersion = catalog.version
            state.encounterProgressRemainder = 0
        }
        if (state.pendingEncounter != null || state.battle != null || state.pendingCapturedPokemon != null) {
            state.encounterXP = 0
            state.encounterProgressRemainder = 0
            return false
        }
        if (epoch == null || epoch != state.encounterEpochId || (credits <= 0 && seconds <= 0)) return false
        val denominator = rules.desktopEncounterSeconds.toLong()
        val maximum = rules.encounterXP.toLong() * denominator
        val old =
            state.encounterXP.coerceIn(0, rules.encounterXP) * denominator +
                state.encounterProgressRemainder.coerceIn(0, rules.desktopEncounterSeconds - 1)
        val units = minOf(maximum, old + minOf(credits, rules.encounterXP.toLong()) * denominator + seconds.toLong() * rules.encounterXP)
        state.encounterXP = (units / denominator).toInt()
        state.encounterProgressRemainder = (units % denominator).toInt()
        return units >= maximum && state.lastResolvedAt?.let { now - it >= rules.encounterCooldownSeconds } != false
    }
}
