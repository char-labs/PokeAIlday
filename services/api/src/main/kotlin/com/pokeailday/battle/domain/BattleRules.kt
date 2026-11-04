package com.pokeailday.battle.domain

data class BattleRules(
    val version: String,
    val playerHitPoints: Int,
    val opponentHitPoints: Int,
    val minimumStrikeDamage: Int,
    val maximumStrikeDamage: Int,
) {
    init {
        require(version.isNotBlank())
        require(playerHitPoints > 0)
        require(opponentHitPoints > 0)
        require(minimumStrikeDamage > 0)
        require(maximumStrikeDamage >= minimumStrikeDamage)
    }
}
