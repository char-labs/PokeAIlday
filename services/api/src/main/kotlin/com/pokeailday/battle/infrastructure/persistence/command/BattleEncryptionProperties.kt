package com.pokeailday.battle.infrastructure.persistence.command

import org.springframework.boot.context.properties.ConfigurationProperties

@ConfigurationProperties("pokeailday.battle")
data class BattleEncryptionProperties(
    val seedEncryptionKey: String,
) {
    override fun toString(): String = "BattleEncryptionProperties(redacted)"
}
