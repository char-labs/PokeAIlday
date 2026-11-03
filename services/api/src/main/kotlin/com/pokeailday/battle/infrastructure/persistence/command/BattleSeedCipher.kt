package com.pokeailday.battle.infrastructure.persistence.command

import com.pokeailday.battle.domain.BattleSeed
import org.springframework.beans.factory.annotation.Value
import org.springframework.stereotype.Component
import java.nio.charset.StandardCharsets
import java.security.SecureRandom
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

@Component
class BattleSeedCipher(
    @Value("\${pokeailday.battle.seed-encryption-key}") encodedKey: String,
) {
    private val key = SecretKeySpec(Base64.getDecoder().decode(encodedKey), "AES")

    init {
        require(key.encoded.size == 32) { "pokeailday.battle.seed-encryption-key must be a Base64-encoded 256-bit key" }
    }

    fun encrypt(seed: BattleSeed): ByteArray {
        val initializationVector = ByteArray(GCM_INITIALIZATION_VECTOR_BYTES).also(SecureRandom()::nextBytes)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key, GCMParameterSpec(GCM_TAG_BITS, initializationVector))
        return initializationVector + cipher.doFinal(seed.reveal().toByteArray(StandardCharsets.UTF_8))
    }

    fun decrypt(ciphertext: ByteArray): BattleSeed {
        require(ciphertext.size > GCM_INITIALIZATION_VECTOR_BYTES)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.DECRYPT_MODE,
            key,
            GCMParameterSpec(GCM_TAG_BITS, ciphertext.copyOfRange(0, GCM_INITIALIZATION_VECTOR_BYTES)),
        )
        return BattleSeed.fromUtf8(
            String(cipher.doFinal(ciphertext.copyOfRange(GCM_INITIALIZATION_VECTOR_BYTES, ciphertext.size)), StandardCharsets.UTF_8),
        )
    }

    private companion object {
        const val GCM_INITIALIZATION_VECTOR_BYTES = 12
        const val GCM_TAG_BITS = 128
    }
}
