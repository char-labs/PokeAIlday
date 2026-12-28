package com.pokeailday.gamesync.api.response

import com.pokeailday.gamesync.domain.snapshot.CloudMember
import java.time.Instant
import java.util.UUID

data class CloudTradeResponse(
    val id: UUID,
    val sender: UUID,
    val recipient: UUID,
    val firstId: UUID,
    val firstVersion: Long,
    val expiresAt: Instant,
    val status: String = "OFFERED",
    val secondId: UUID? = null,
    val secondVersion: Long? = null,
    val firstPet: CloudMember? = null,
    val secondPet: CloudMember? = null,
)
