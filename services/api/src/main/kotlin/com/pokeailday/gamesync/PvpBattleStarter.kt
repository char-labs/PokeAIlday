package com.pokeailday.gamesync

import java.util.UUID

interface PvpBattleStarter {
    fun start(
        id: UUID,
        first: UUID,
        second: UUID,
    ): UUID
}
