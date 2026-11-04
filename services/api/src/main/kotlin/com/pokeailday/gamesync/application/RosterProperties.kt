package com.pokeailday.gamesync.application

import org.springframework.boot.context.properties.ConfigurationProperties

@ConfigurationProperties("pokeailday.game-policy.roster")
data class RosterProperties(
    val maximumPokemonCount: Int = 6,
)
