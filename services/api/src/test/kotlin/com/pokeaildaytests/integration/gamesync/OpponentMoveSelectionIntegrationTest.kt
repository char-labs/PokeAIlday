package com.pokeaildaytests.integration.gamesync

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.battle.api.OpponentMovePolicy
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.gamesync.application.GameSaveApplicationService
import com.pokeailday.gamesync.application.MoveLearningService
import com.pokeailday.gamesync.application.PokemonStats
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveBattle
import com.pokeailday.gamesync.domain.snapshot.SaveEncounter
import com.pokeailday.gamesync.domain.snapshot.SaveIndividualStats
import com.pokeailday.gamesync.domain.snapshot.SaveLearning
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import com.pokeaildaytests.support.seedAccount
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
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
@SpringBootTest(classes = [PokeAIldayApplication::class])
@ActiveProfiles("test")
class OpponentMoveSelectionIntegrationTest
    @Autowired
    constructor(
        private val commands: GameCommandService,
        private val gameSaves: GameSaveApplicationService,
        private val learning: MoveLearningService,
        private val catalog: BattleCatalog,
        private val wildCatalog: WildCatalog,
        private val saves: GameSaveRepository,
        private val codec: GameSnapshotCodec,
        private val dsl: DSLContext,
    ) {
        @Test fun `server turn picks stronger fourfold move decrements its PP and replay never executes twice`() {
            val owner = UUID.randomUUID()
            val initial = state()
            seed(owner, initial)
            val request = GameCommandRequest(UUID.randomUUID(), 1, "strike", item = "0")
            val response = commands.execute(owner, request)
            val battle = requireNotNull(response.state.battle)
            assertEquals(OpponentMovePolicy.EXPECTED_DAMAGE, battle.opponentPolicy)
            val before = initial.battle!!.wild.moves
            for (index in before.indices) {
                assertEquals(before[index].pp - if (before[index].moveId == 53) 1 else 0, battle.wild.moves[index].pp)
            }
            val events = requireNotNull(response.presentation).events
            assertTrue(
                events.any {
                    it.side == "opponent" && it.kind == "move" && it.move ==
                        catalog
                            .active()
                            .rules
                            .move(53)
                            .name &&
                        it.effectiveness == 400
                },
            )
            assertEquals(response, commands.execute(owner, request))
            assertEquals(response.state, saves.find(owner)!!.state)
        }

        @Test fun `new battle pins policy and client cannot downgrade or drop it in full save writes`() {
            val owner = dsl.seedAccount()
            val initial = state()
            initial.pendingEncounter = SaveEncounter(initial.battle!!.wild, 0.0)
            initial.battle = null
            seed(owner, initial)
            val request = GameCommandRequest(UUID.randomUUID(), 1, "startBattle")
            val response = commands.execute(owner, request)
            assertEquals(OpponentMovePolicy.EXPECTED_DAMAGE, response.state.battle!!.opponentPolicy)
            assertEquals(response, commands.execute(owner, request))
            for (policy in listOf(null, OpponentMovePolicy.LEGACY_RANDOM)) {
                val changed = codec.copy(response.state)
                changed.battle!!.opponentPolicy = policy
                assertThrows(ResponseStatusException::class.java) { gameSaves.put(owner, SaveWriteRequest(response.version, 1, changed)) }
            }
            assertEquals(response.state, saves.find(owner)!!.state)
        }

        @Test fun `ongoing legacy battles stay legacy and all exhausted moves still use struggle`() {
            val legacyOwner = UUID.randomUUID()
            val legacy = state().also { it.battle!!.opponentPolicy = null }
            seed(legacyOwner, legacy)
            val old = commands.execute(legacyOwner, GameCommandRequest(UUID.randomUUID(), 1, "strike", item = "0"))
            assertNull(old.state.battle!!.opponentPolicy)
            val owner = UUID.randomUUID()
            val exhausted = state()
            exhausted.battle!!
                .wild.moves
                .forEach { it.pp = 0 }
            seed(owner, exhausted)
            val response = commands.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "strike", item = "0"))
            assertTrue(
                response.presentation!!.events.any {
                    it.side == "opponent" && it.move ==
                        catalog
                            .active()
                            .rules
                            .move(165)
                            .name
                },
            )
            assertTrue(
                response.state.battle!!
                    .wild.moves
                    .all { it.pp == 0 },
            )
        }

        private fun state(): GameSaveState {
            val player = pokemon(47, 100, listOf(74))
            val foe = pokemon(6, 42, listOf(52, 53, 17))
            return GameSaveState(
                serverAuthority = true,
                activeID = player.id,
                pokemon = mutableListOf(player),
                battle =
                    SaveBattle(
                        wild = foe,
                        rulesVersion = "hgss-battle-v2",
                        opponentPolicy = OpponentMovePolicy.EXPECTED_DAMAGE,
                    ),
            )
        }

        private fun pokemon(
            dex: Int,
            level: Int,
            moves: List<Int>,
        ): SavePokemon {
            val wild = wildCatalog.active()
            val published = catalog.active()
            val rules = published.rules
            val species = wild.rules.species.first { it.dexNumber == dex }
            val nature = wild.rules.natures.first()
            val ivs = MutableList(6) { 31 }
            val stats = PokemonStats.calculate(species.baseStats, ivs, level, nature)
            require(moves.all { id -> rules.species(dex).learnset.any { it.moveId == id && it.level <= level } })
            return SavePokemon(
                id = UUID.randomUUID().toString(),
                hp = stats[0],
                progression = SaveProgression(profile = SaveProfile(species.name, level, (level * 100).toLong())),
                moves = moves.map { learning.learnedMove(rules.move(it)) }.toMutableList(),
                serverStats = SaveIndividualStats(wild.version, dex, ivs, nature.name, stats.toMutableList(), species.captureRate),
                learning =
                    SaveLearning(
                        published.version,
                        level,
                        dex,
                        rules
                            .species(dex)
                            .learnset
                            .filter {
                                it.level <= level
                            }.map { it.moveId }
                            .distinct()
                            .toMutableList(),
                    ),
            )
        }

        private fun seed(
            owner: UUID,
            state: GameSaveState,
        ) {
            codec.validate(state)
            dsl
                .insertInto(table("game_saves"))
                .columns(
                    field("user_id", SQLDataType.UUID),
                    field("version", SQLDataType.BIGINT),
                    field("schema_version", SQLDataType.INTEGER),
                    field("state", SQLDataType.JSONB),
                ).values(owner, 1L, 1, JSONB.valueOf(codec.encode(state)))
                .execute()
        }

        companion object {
            @Container @JvmStatic
            val postgres = PostgreSQLContainer("postgres:18-alpine")

            @DynamicPropertySource @JvmStatic
            fun database(registry: DynamicPropertyRegistry) {
                registry.add("spring.datasource.url", postgres::getJdbcUrl)
                registry.add("spring.datasource.username", postgres::getUsername)
                registry.add("spring.datasource.password", postgres::getPassword)
            }
        }
    }
