package com.pokeailday.battle.domain

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import java.util.UUID

class BattleTest {
    private val rules =
        BattleRules(
            version = "npc-v1",
            playerHitPoints = 10,
            opponentHitPoints = 10,
            minimumStrikeDamage = 2,
            maximumStrikeDamage = 2,
        )

    @Test
    fun `same seed and action resolve to the same ordered events`() {
        val commandId = UUID.fromString("00000000-0000-0000-0000-000000000010")
        val first = newBattle().submit(BattleAction.STRIKE, commandId, expectedStateVersion = 0)
        val second = newBattle().submit(BattleAction.STRIKE, commandId, expectedStateVersion = 0)

        assertEquals(first.events, second.events)
        assertEquals(first.snapshot, second.snapshot)
        assertFalse(first.replayed)
        assertFalse(second.replayed)
        assertEquals(1, first.snapshot.stateVersion)
        assertTrue(first.events.zipWithNext().all { (left, right) -> left.sequence + 1 == right.sequence })
    }

    @Test
    fun `repeated command returns its original result without creating events`() {
        val battle = newBattle()
        val commandId = UUID.randomUUID()

        val first = battle.submit(BattleAction.STRIKE, commandId, expectedStateVersion = 0)
        val repeated = battle.submit(BattleAction.STRIKE, commandId, expectedStateVersion = 0)

        assertEquals(first.events, repeated.events)
        assertEquals(first.snapshot, repeated.snapshot)
        assertTrue(repeated.replayed)
        assertEquals(1, battle.snapshot().stateVersion)
    }

    @Test
    fun `stale state version does not mutate the battle`() {
        val battle = newBattle()
        battle.submit(BattleAction.STRIKE, UUID.randomUUID(), expectedStateVersion = 0)
        val before = battle.snapshot()

        assertThrows<StaleBattleVersion> {
            battle.submit(BattleAction.STRIKE, UUID.randomUUID(), expectedStateVersion = 0)
        }

        assertEquals(before, battle.snapshot())
    }

    @Test
    fun `seed is revealed only after the terminal turn`() {
        val battle =
            Battle.start(
                id = UUID.randomUUID(),
                ownerId = UUID.randomUUID(),
                rules = rules.copy(opponentHitPoints = 2),
                seed = BattleSeed.fromUtf8("test-seed"),
            )

        assertNull(battle.snapshot().seedReveal)
        assertNotEquals(BattleStatus.WON, battle.snapshot().status)

        val result = battle.submit(BattleAction.STRIKE, UUID.randomUUID(), expectedStateVersion = 0)

        assertEquals(BattleStatus.WON, result.snapshot.status)
        assertEquals("test-seed", result.snapshot.seedReveal)
        assertTrue(result.events.any { it is BattleEvent.BattleSeedRevealed })
    }

    private fun newBattle() =
        Battle.start(
            id = UUID.fromString("00000000-0000-0000-0000-000000000001"),
            ownerId = UUID.fromString("00000000-0000-0000-0000-000000000002"),
            rules = rules,
            seed = BattleSeed.fromUtf8("test-seed"),
        )
}
