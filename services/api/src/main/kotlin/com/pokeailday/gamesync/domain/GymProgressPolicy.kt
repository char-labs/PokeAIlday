package com.pokeailday.gamesync.domain

import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveGymProgress

object GymProgressPolicy {
    fun tier(state: GameSaveState): Int = tier(state.gymProgress)

    fun tier(progress: SaveGymProgress?): Int {
        if (progress == null) return 0
        require(progress.rulesVersion == KantoGymCatalog.VERSION) { "Unsupported gym progress version" }
        val badges = progress.clearedBadges
        require(badges.size <= KantoGymCatalog.gyms.size && badges == KantoGymCatalog.gyms.take(badges.size).map { it.id }) {
            "Gym progress must be a consecutive sequence of verified victories"
        }
        return badges.size
    }
}
