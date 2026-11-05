package com.pokeailday.gamesync.domain.snapshot

/** Shared field state. Weather duration advances only with a committed battle turn. */
class SaveWeather(
    var kind: String = "sun",
    var remainingTurns: Int = 5,
) : SnapshotValue() {
    override fun fields(): List<Any?> = listOf(kind, remainingTurns)
}
