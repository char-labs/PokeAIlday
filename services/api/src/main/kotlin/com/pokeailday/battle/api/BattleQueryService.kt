package com.pokeailday.battle.api

import java.util.UUID

interface BattleQueryService {
    fun getBattle(
        ownerId: UUID,
        battleId: UUID,
    ): BattleDetailView?
}
