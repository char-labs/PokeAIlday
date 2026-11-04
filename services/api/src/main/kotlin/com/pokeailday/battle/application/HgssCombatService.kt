package com.pokeailday.battle.application

import com.pokeailday.battle.api.HgssCombatEngine
import com.pokeailday.battle.domain.HgssCombatRules
import org.springframework.stereotype.Component

@Component
class HgssCombatService : HgssCombatEngine by HgssCombatRules()
