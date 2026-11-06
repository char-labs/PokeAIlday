package com.pokeailday.battle.domain
import tools.jackson.databind.json.JsonMapper
import tools.jackson.module.kotlin.KotlinModule

internal object AbilityRuleFixture {
    val rules =
        run {
            val mapper = JsonMapper.builder().addModule(KotlinModule.Builder().build()).build()
            val json =
                requireNotNull(
                    javaClass.getResourceAsStream("/reference/hgss-abilities.json"),
                ).bufferedReader().use { it.readText() }
            val data = mapper.readValue(json, AbilityFixtureReference::class.java)
            BattleRuleFixture.rules.copy(
                abilities = data.abilities,
                species = BattleRuleFixture.rules.species.map { it.copy(abilities = data.species.getValue(it.dexNumber.toString())) },
                moves = BattleRuleFixture.rules.moves.map { it.copy(sound = it.id in data.soundMoves) },
            )
        }
}
