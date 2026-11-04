package com.pokeailday.battle.domain

import java.nio.charset.StandardCharsets
import java.security.MessageDigest

class BattleSeed private constructor(
    private val value: String,
) {
    val commit: String = sha256(value)

    fun reveal(): String = value

    fun roll(
        purpose: String,
        minimum: Int,
        maximum: Int,
    ): Int {
        require(minimum <= maximum)
        val hash =
            MessageDigest
                .getInstance("SHA-256")
                .digest("$value:$purpose".toByteArray(StandardCharsets.UTF_8))
        val unsigned =
            ((hash[0].toInt() and 0xff) shl 24) or
                ((hash[1].toInt() and 0xff) shl 16) or
                ((hash[2].toInt() and 0xff) shl 8) or
                (hash[3].toInt() and 0xff)
        return minimum + (unsigned.toLong() and 0xffff_ffffL).rem((maximum - minimum + 1).toLong()).toInt()
    }

    companion object {
        fun fromUtf8(value: String): BattleSeed {
            require(value.isNotBlank())
            return BattleSeed(value)
        }

        private fun sha256(value: String): String =
            MessageDigest
                .getInstance("SHA-256")
                .digest(value.toByteArray(StandardCharsets.UTF_8))
                .joinToString("") { "%02x".format(it) }
    }
}
