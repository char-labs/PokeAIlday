package com.pokeailday.battle.domain

interface BattleRepository {
    fun save(battle: Battle): Battle
}
