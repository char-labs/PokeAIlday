package com.pokeailday.gamesync

import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.api.response.GameSaveResponse
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.gamesync.application.GameSaveApplicationService
import com.pokeailday.gamesync.application.GameSaveWriteResult
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveBattle
import com.pokeailday.gamesync.domain.snapshot.SaveEncounter
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import com.pokeaildaytests.support.seedAccount
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.web.server.ResponseStatusException
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.util.UUID

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest
@ActiveProfiles("test")
class EncounterProgressIntegrationTest
    @Autowired
    constructor(
        private val saves: GameSaveApplicationService,
        private val commands: GameCommandService,
        private val catalog: WildCatalog,
        private val codec: GameSnapshotCodec,
        private val dsl: DSLContext,
    ) {
        @Test
        fun `active immutable policy requires 25 credits with separate three minute encounter cooldown`() {
            assertEquals("hgss-wild-v6", catalog.active().version)
            assertEquals(25, catalog.active().rules.encounterXP)
            assertEquals(180, catalog.active().rules.encounterCooldownSeconds)
            assertEquals(180, catalog.active().rules.desktopEncounterSeconds)
            assertEquals(75, catalog.get("hgss-wild-v5").rules.encounterXP)
            assertEquals(1200, catalog.active().rules.cooldownSeconds)
            assertEquals(100, catalog.get("hgss-wild-v3").rules.encounterXP)
            val below = UUID.randomUUID()
            save(below, state(24))
            assertThrows(ResponseStatusException::class.java) { command(below, 1, "encounter") }
            val ready = UUID.randomUUID()
            save(ready, state(75))
            val encounter = command(ready, 1, "encounter")
            assertNotNull(encounter.state.pendingEncounter)
            assertEquals(0, encounter.state.encounterXP)
        }

        @Test
        fun `snapshot progress caps without mutating caller and old overflow is discarded on encounter`() {
            val owner = UUID.randomUUID()
            val incoming = state(7500)
            val saved = save(owner, incoming)
            assertEquals(25, saved.state.encounterXP)
            assertEquals(7500, incoming.encounterXP)
            overwrite(owner, incoming)
            val appeared = command(owner, saved.version, "encounter")
            assertEquals(0, appeared.state.encounterXP)
            assertNotNull(appeared.state.pendingEncounter)
        }

        @Test
        fun `pending encounter battle and party resolution cannot bank XP through snapshots`() {
            for (blocked in listOf("encounter", "battle", "capture")) {
                val owner = UUID.randomUUID()
                val incoming = state(500)
                val wild = pokemon()
                when (blocked) {
                    "encounter" -> {
                        incoming.pendingEncounter = SaveEncounter(wild, 0.0)
                    }

                    "battle" -> {
                        incoming.battle = SaveBattle(wild)
                    }

                    "capture" -> {
                        while (incoming.pokemon.size < 6) incoming.pokemon.add(pokemon())
                        incoming.pendingCapturedPokemon = wild
                    }
                }
                incoming.processedTokens = 10000
                val first = save(owner, incoming)
                assertEquals(0, first.state.encounterXP)
                val updated = codec.copy(first.state)
                updated.encounterXP = 1000
                updated.processedTokens = 20000
                val updatedMember = updated.pokemon.first()
                updatedMember.progression.profile.experience += 100
                val result = saves.put(owner, SaveWriteRequest(first.version, 1, updated)) as GameSaveWriteResult.Saved
                assertEquals(0, result.save.state.encounterXP)
                assertEquals(20000L, result.save.state.processedTokens)
                val savedState = result.save.state
                val savedMember = savedState.pokemon.first()
                assertEquals(1100L, savedMember.progression.profile.experience)
            }
        }

        @Test
        fun `old blocked XP cannot survive running away or bypass fresh activity after cooldown`() {
            val owner = UUID.randomUUID()
            save(owner, state(75))
            val encounter = command(owner, 1, "encounter")
            val legacy = codec.copy(encounter.state)
            legacy.encounterXP = 7500
            overwrite(owner, legacy)
            val resolved = command(owner, encounter.version, "runAway")
            assertEquals(0, resolved.state.encounterXP)
            val withoutCooldown = codec.copy(resolved.state)
            withoutCooldown.lastResolvedAt = null
            overwrite(owner, withoutCooldown)
            assertThrows(ResponseStatusException::class.java) { command(owner, resolved.version, "encounter") }
        }

        private fun state(xp: Int): GameSaveState {
            val member = pokemon()
            return GameSaveState(activeID = member.id, pokemon = mutableListOf(member), encounterXP = xp)
        }

        private fun pokemon(): SavePokemon =
            SavePokemon(
                id = UUID.randomUUID().toString(),
                hp = 30,
                progression = SaveProgression(profile = SaveProfile("Bulbasaur", 10, 1000)),
            )

        private fun save(
            owner: UUID,
            state: GameSaveState,
        ): GameSaveResponse {
            dsl.seedAccount(owner)
            return (saves.put(owner, SaveWriteRequest(0, 1, state)) as GameSaveWriteResult.Saved).save
        }

        private fun command(
            owner: UUID,
            version: Long,
            action: String,
        ): GameSaveResponse = commands.execute(owner, GameCommandRequest(UUID.randomUUID(), version, action))

        private fun overwrite(
            owner: UUID,
            state: GameSaveState,
        ) {
            dsl
                .update(table(name("game_saves")))
                .set(field(name("state"), SQLDataType.JSONB), JSONB.valueOf(codec.encode(state)))
                .where(field(name("user_id"), SQLDataType.UUID).eq(owner))
                .execute()
        }

        companion object {
            @Container
            @JvmStatic
            val postgres = PostgreSQLContainer("postgres:18-alpine")

            @DynamicPropertySource
            @JvmStatic
            fun databaseProperties(registry: DynamicPropertyRegistry) {
                registry.add("spring.datasource.url", postgres::getJdbcUrl)
                registry.add("spring.datasource.username", postgres::getUsername)
                registry.add("spring.datasource.password", postgres::getPassword)
            }
        }
    }
