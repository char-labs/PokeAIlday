package com.pokeailday.gamesync.application

import com.pokeailday.gamesync.domain.snapshot.CloudState
import java.util.UUID

/** Synchronous validation inside the account lock only. Never publish to a durable event listener. */
class CloudSaveChanging(
    val userId: UUID,
    val state: CloudState,
)
