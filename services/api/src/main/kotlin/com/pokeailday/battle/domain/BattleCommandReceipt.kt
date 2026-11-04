package com.pokeailday.battle.domain

import java.util.UUID

data class BattleCommandReceipt(
    val commandId: UUID,
    val result: BattleCommandResult,
)
