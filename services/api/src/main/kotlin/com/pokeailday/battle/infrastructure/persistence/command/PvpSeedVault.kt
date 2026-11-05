package com.pokeailday.battle.infrastructure.persistence.command

import com.pokeailday.battle.api.BattleSeedVault
import com.pokeailday.battle.domain.BattleSeed
import org.springframework.stereotype.Component
import java.util.Base64

@Component
class PvpSeedVault(
    private val cipher: BattleSeedCipher,
) : BattleSeedVault {
    override fun protect(seed: String): String = Base64.getEncoder().encodeToString(cipher.encrypt(BattleSeed.fromUtf8(seed)))

    override fun reveal(ciphertext: String): String = cipher.decrypt(Base64.getDecoder().decode(ciphertext)).reveal()
}
