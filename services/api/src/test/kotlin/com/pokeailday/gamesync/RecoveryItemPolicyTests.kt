package com.pokeailday.gamesync

import com.pokeailday.catalog.api.ItemOffer
import com.pokeailday.gamesync.application.RecoveryItemPolicy
import com.pokeaildaytests.support.pokemonSnapshot
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import tools.jackson.databind.ObjectMapper

class RecoveryItemPolicyTests {
    private val mapper = ObjectMapper()
    private val potion = ItemOffer("potion", "상처약", 300, 0, 5, 20, 0, "", false)

    private fun target(
        hp: Int = 20,
        status: String? = null,
    ) = pokemonSnapshot(
        mapper.readTree(
            mapper.writeValueAsString(
                mapOf(
                    "id" to "00000000-0000-0000-0000-000000000001",
                    "hp" to hp,
                    "status" to status,
                    "progression" to mapOf("profile" to mapOf("level" to 10)),
                    "moves" to
                        listOf(
                            mapOf("name" to "Tackle", "pp" to 35, "maxPP" to 35, "ppUps" to 3),
                            mapOf("name" to "Growl", "pp" to 0, "maxPP" to 20, "ppUps" to 0),
                        ),
                ),
            ),
        ),
    )

    @Test fun `HP medicine never revives and does not affect full HP targets`() {
        assertNull(RecoveryItemPolicy.reason(potion, target(), 1, false))
        assertEquals("FULL_HP", RecoveryItemPolicy.reason(potion, target(40), 1, false))
        assertEquals("FAINTED", RecoveryItemPolicy.reason(potion, target(0), 1, false))
        assertEquals("NO_STOCK", RecoveryItemPolicy.reason(potion, target(), 0, false))
    }

    @Test fun `status medicine requires a matching condition`() {
        val antidote = potion.copy(healingHP = 0, curesStatus = "poison")
        assertNull(RecoveryItemPolicy.reason(antidote, target(status = "poison"), 1, false))
        assertEquals("NO_MATCHING_STATUS", RecoveryItemPolicy.reason(antidote, target(status = "burn"), 1, false))
        assertEquals("NO_MATCHING_STATUS", RecoveryItemPolicy.reason(antidote, target(), 1, false))
    }

    @Test fun `PP options distinguish eligible moves and reject battle PP Up`() {
        val ether = potion.copy(healingHP = 0, ppRestore = 10)
        val options = RecoveryItemPolicy.options(ether, target(), 1, false)
        assertTrue(options.canUse)
        assertFalse(options.moves[0].canUse)
        assertTrue(options.moves[1].canUse)
        val ppUp = ether.copy(ppRestore = 0, ppUp = true)
        assertEquals("MAX_PP_UPS", RecoveryItemPolicy.reason(ppUp, target(), 1, false, 0))
        assertNull(RecoveryItemPolicy.reason(ppUp, target(), 1, false, 1))
        assertEquals("NOT_IN_BATTLE", RecoveryItemPolicy.reason(ppUp, target(), 1, true, 1))
        assertEquals("INVALID_MOVE", RecoveryItemPolicy.reason(ether, target(), 1, false, 8))
    }
}
