package com.pokeailday.gamesync.application

import org.springframework.scheduling.annotation.Scheduled
import org.springframework.stereotype.Component

@Component
class PvpRecoveryScheduler(
    private val service: PvpBattleService,
) {
    @Scheduled(fixedDelay = 5000)
    fun recover() = service.recoverPending()
}
