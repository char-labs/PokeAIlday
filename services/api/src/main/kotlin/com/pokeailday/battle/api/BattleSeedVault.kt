package com.pokeailday.battle.api

interface BattleSeedVault {
    fun protect(seed: String): String

    fun reveal(ciphertext: String): String
}
