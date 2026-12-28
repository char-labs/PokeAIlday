package com.pokeailday.identity
import java.util.UUID

data class AccountProfile(
    val id: UUID,
    val nickname: String,
    val githubLogin: String? = nickname,
    val providers: List<String> = listOf("github"),
)
