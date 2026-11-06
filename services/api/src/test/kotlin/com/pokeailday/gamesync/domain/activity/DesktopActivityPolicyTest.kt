package com.pokeailday.gamesync.domain.activity

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import java.time.Instant
import java.time.ZoneOffset
import java.util.UUID

class DesktopActivityPolicyTest {
    private val device = UUID.randomUUID()
    private val start = Instant.parse("2026-11-06T12:00:00Z")

    private fun tick(
        state: DesktopActivityState?,
        offset: Long,
        seconds: Int = 15,
        client: UUID = device,
    ) = DesktopActivityPolicy.observe(state, start.plusSeconds(offset), client, seconds, 60, 60, 120)

    @Test fun `baseline and continuous elapsed time award one xp per minute`() {
        var state = tick(null, 0).state
        for (time in listOf(15L, 30L, 45L)) {
            val result = tick(state, time)
            assertEquals(0, result.awardedXp)
            state = result.state
        }
        val result = tick(state, 60)
        assertEquals(1, result.awardedXp)
        assertEquals(0, result.state.seconds)
        assertEquals(0, tick(result.state, 60).awardedXp)
    }

    @Test fun `idle gaps device changes and cli activity clear partial time`() {
        val state = tick(tick(null, 0).state, 30, 30).state
        assertEquals(0, tick(state, 90).state.seconds)
        assertEquals(0, tick(state, 45, client = UUID.randomUUID()).state.seconds)
        assertEquals(0, tick(state, 45, 0).state.seconds)
        assertEquals(0, tick(state.copy(lastCliAt = start.plusSeconds(40)), 45).state.seconds)
        assertEquals(5, tick(state.copy(seconds = 0), 35, 30).state.seconds)
    }

    @Test fun `daily cap and midnight never carry unused seconds`() {
        val state = DesktopActivityState(start.atOffset(ZoneOffset.UTC).toLocalDate(), 59, 50, start, device)
        val capped = tick(state, 30, 30)
        assertEquals(1, capped.awardedXp)
        assertEquals(60, capped.state.xp)
        assertEquals(0, capped.state.seconds)
        assertEquals(0, tick(capped.state, 60, 30).awardedXp)
        val next = tick(state, 86400)
        assertEquals(0, next.state.xp)
        assertEquals(0, next.state.seconds)
    }
}
