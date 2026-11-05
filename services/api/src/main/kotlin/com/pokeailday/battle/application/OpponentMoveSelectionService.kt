package com.pokeailday.battle.application
import com.pokeailday.battle.api.HgssCombatEngine
import com.pokeailday.battle.api.OpponentMoveSelector
import com.pokeailday.battle.domain.ExpectedDamageMoveSelector
import org.springframework.stereotype.Component

@Component
class OpponentMoveSelectionService(
    engine: HgssCombatEngine,
) : OpponentMoveSelector by ExpectedDamageMoveSelector(engine)
