package com.pokeailday.gamesync.application

data class RecoveryOptions(
    val item: String,
    val saveVersion: Long,
    val targets: List<RecoveryTargetOption>,
)
