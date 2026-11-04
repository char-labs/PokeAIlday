package com.pokeailday.identity.application

import java.security.MessageDigest

object TokenHash {
    fun sha256(value: String): String =
        MessageDigest
            .getInstance("SHA-256")
            .digest(value.toByteArray())
            .joinToString("") { "%02x".format(it) }
}
