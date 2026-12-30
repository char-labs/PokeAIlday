package com.pokeaildaytests.integration.gamesync

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.battle.api.AbilityActivation
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.request.PvpActionRequest
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.gamesync.application.GameSaveApplicationService
import com.pokeailday.gamesync.application.MoveLearningService
import com.pokeailday.gamesync.application.PokemonAbilityService
import com.pokeailday.gamesync.application.PokemonStats
import com.pokeailday.gamesync.application.PvpBattleService
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveBattle
import com.pokeailday.gamesync.domain.snapshot.SaveEncounter
import com.pokeailday.gamesync.domain.snapshot.SaveIndividualStats
import com.pokeailday.gamesync.domain.snapshot.SaveInventory
import com.pokeailday.gamesync.domain.snapshot.SaveLearning
import com.pokeailday.gamesync.domain.snapshot.SavePendingEvolution
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import org.jooq.DSLContext
import org.jooq.JSONB
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotNull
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
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.server.ResponseStatusException
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.util.Random
import java.util.UUID
import java.util.concurrent.Callable
import java.util.concurrent.Executors

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(classes = [PokeAIldayApplication::class])
@ActiveProfiles("test")
class BattleAbilityIntegrationTest
    @Autowired
    constructor(
        private val catalog: BattleCatalog,
        private val wild: WildCatalog,
        private val learning: MoveLearningService,
        private val abilities: PokemonAbilityService,
        private val commands: GameCommandService,
        private val saves: GameSaveRepository,
        private val codec: GameSnapshotCodec,
        private val saveService: GameSaveApplicationService,
        private val pvp: PvpBattleService,
        private val tx: TransactionTemplate,
        private val dsl: DSLContext,
    ) {
        @Test fun `v3 is additive contains legal Gen IV slots and preserves Gengar levitate without hidden traits`() {
            // v4 renames moves only, so v3's ability content is what the active catalog carries.
            val current = catalog.active()
            assertEquals("hgss-battle-v4", current.version)
            assertEquals("화염자동차", current.rules.move(172).displayName)
            assertEquals(151, current.rules.species.size)
            assertTrue(current.rules.species.all { it.abilities.isNotEmpty() && it.abilities.all { a -> a.slot in 1..2 } })
            assertEquals(
                listOf(26),
                current.rules
                    .species(94)
                    .abilities
                    .map { it.abilityId },
            )
            assertEquals(
                listOf(26),
                current.rules
                    .species(109)
                    .abilities
                    .map { it.abilityId },
            )
            assertFalse(
                current.rules
                    .species(124)
                    .abilities
                    .any { it.abilityId == 87 },
            )
            assertEquals(9, current.rules.abilities.count { it.supported })
            assertTrue(current.rules.move(45).sound)
            assertTrue(
                catalog
                    .get("hgss-battle-v1")
                    .rules.abilities
                    .isEmpty(),
            )
            assertTrue(
                catalog
                    .get("hgss-battle-v2")
                    .rules.species
                    .all { it.abilities.isEmpty() },
            )
            assertFalse(
                catalog
                    .get("hgss-battle-v2")
                    .rules
                    .move(45)
                    .sound,
            )
        }

        @Test fun `existing assignment is committed once across replay concurrency and cannot be changed by client`() {
            val owner = UUID.randomUUID()
            val original = pokemon(94, 40, listOf(122))
            val initial = state(original)
            val before = codec.copy(original)
            seed(owner, initial)
            val request = GameCommandRequest(UUID.randomUUID(), 1, "refreshLearning")
            val response = commands.execute(owner, request)
            val assigned = response.state.pokemon.single()
            assertEquals(26, assigned.ability!!.abilityId)
            assertEquals(before.hp, assigned.hp)
            assertEquals(before.serverStats, assigned.serverStats)
            assertEquals(before.progression, assigned.progression)
            assertNull(original.ability)
            Executors.newVirtualThreadPerTaskExecutor().use { pool ->
                val outcomes = pool.invokeAll(List(8) { Callable { commands.execute(owner, request) } }).map { it.get() }
                assertTrue(outcomes.all { it == response })
            }
            val after = commands.execute(owner, GameCommandRequest(UUID.randomUUID(), response.version, "refreshLearning"))
            assertEquals(
                assigned.ability,
                after.state.pokemon
                    .single()
                    .ability,
            )
            assertEquals(after.state, saves.find(owner)!!.state)
            val tampered = codec.copy(after.state)
            tampered.pokemon
                .single()
                .ability!!
                .abilityId = 11
            assertThrows(ResponseStatusException::class.java) { saveService.put(owner, SaveWriteRequest(after.version, 1, tampered)) }
        }

        @Test fun `new encounter assigns a legal persisted ability and capture retains the exact wild descriptor`() {
            val owner = UUID.randomUUID()
            val initial =
                state(pokemon(25, 40, listOf(85))).also {
                    it.encounterXP =
                        wild.active().rules.encounterXP
                }
            seed(owner, initial)
            val request = GameCommandRequest(UUID.randomUUID(), 1, "encounter")
            val response = commands.execute(owner, request)
            val generated = response.state.pendingEncounter!!.pokemon
            val trait = requireNotNull(generated.ability)
            assertTrue(
                catalog.get(trait.catalogVersion).rules.species(trait.dexNumber).abilities.any {
                    it.slot == trait.slot &&
                        it.abilityId == trait.abilityId
                },
            )
            assertEquals(response, commands.execute(owner, request))
            val captureOwner = UUID.randomUUID()
            val foe = pokemon(109, 20, listOf(108)).also { it.hp = 1 }
            val capture =
                state(pokemon(25, 40, listOf(85))).also {
                    it.pendingEncounter = SaveEncounter(foe, 0.0)
                    it.inventory = SaveInventory(linkedMapOf("ultraBall" to 1))
                }
            seed(captureOwner, capture)
            val started = commands.execute(captureOwner, GameCommandRequest(UUID.randomUUID(), 1, "startBattle"))
            val before = requireNotNull(started.state.battle).wild.ability
            val attempt = GameCommandRequest(UUID.randomUUID(), started.version, "capture", item = "ultraBall")
            val caught = commands.execute(captureOwner, attempt)
            assertEquals(
                before,
                caught.state.pokemon
                    .first { it.id == foe.id }
                    .ability,
            )
            assertEquals(0, caught.state.inventory.stacks["ultraBall"] ?: 0)
            assertEquals(caught, commands.execute(captureOwner, attempt))
        }

        @Test fun `level evolution remaps same legal slot without rerolling IVs or nature`() {
            val owner = UUID.randomUUID()
            val source = pokemon(46, 24, listOf(10))
            source.progression.pendingEvolution = SavePendingEvolution("Paras", "Parasect", 24)
            abilities.assign(
                source,
                rng =
                    object : Random(0) {
                        override fun nextInt(bound: Int): Int = bound - 1
                    },
            )
            assertEquals(2, source.ability!!.slot)
            val before = codec.copy(source)
            seed(owner, state(source))
            val evolved =
                commands
                    .execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "acceptEvolution"))
                    .state.pokemon
                    .single()
            assertEquals("Parasect", evolved.progression.profile.speciesName)
            assertEquals(2, evolved.ability!!.slot)
            assertEquals(87, evolved.ability!!.abilityId)
            assertEquals(47, evolved.ability!!.dexNumber)
            assertEquals(before.id, evolved.id)
            assertEquals(before.serverStats!!.ivs, evolved.serverStats!!.ivs)
            assertEquals(before.serverStats!!.nature, evolved.serverStats!!.nature)
        }

        @Test fun `actual v3 earthquake consumes PP but levitate prevents damage while v2 remains unchanged`() {
            fun initial(version: String): GameSaveState {
                val value = state(pokemon(51, 60, listOf(89)))
                value.battle =
                    SaveBattle(wild = pokemon(109, 30, listOf(108)), rulesVersion = version, opponentPolicy = "expected-damage-v1")
                return value
            }
            val owner = UUID.randomUUID()
            val state = initial("hgss-battle-v3")
            val hp = state.battle!!.wild.hp
            val pp =
                state.pokemon
                    .single()
                    .moves
                    .single()
                    .pp
            seed(owner, state)
            val response = commands.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "strike", item = "0"))
            assertEquals(
                hp,
                response.state.battle!!
                    .wild.hp,
            )
            assertEquals(
                pp - 1,
                response.state.pokemon
                    .single()
                    .moves
                    .single()
                    .pp,
            )
            assertTrue(response.presentation!!.events.any { it.abilityId == 26 && it.abilityAction == AbilityActivation.IMMUNE })
            val oldOwner = UUID.randomUUID()
            seed(oldOwner, initial("hgss-battle-v2"))
            val legacy = commands.execute(oldOwner, GameCommandRequest(UUID.randomUUID(), 1, "strike", item = "0"))
            assertFalse(legacy.presentation!!.events.any { it.kind == "ability" })
            assertTrue(legacy.presentation!!.events.any { it.side == "player" && it.hpAfter < it.hpBefore })
        }

        @Test fun `new PvP snapshot activates identical absorption and does not apply a repeated turn twice`() {
            val first = UUID.randomUUID()
            val second = UUID.randomUUID()
            val pikachu = pokemon(25, 40, listOf(85))
            val jolteon = pokemon(135, 40, listOf(39)).also { it.hp = it.maximumHP() / 2 }
            seed(first, state(pikachu))
            seed(second, state(jolteon))
            val match = UUID.randomUUID()
            tx.executeWithoutResult { pvp.start(match, first, second) }
            val a = PvpActionRequest(UUID.randomUUID(), 1, "MOVE", 0)
            val b = PvpActionRequest(UUID.randomUUID(), 1, "MOVE", 0)
            pvp.submit(first, match, a)
            pvp.submit(second, match, b)
            val current = pvp.get(first, match)
            assertTrue(current.events.any { it.abilityId == 10 && it.abilityAction == AbilityActivation.HEAL })
            val after =
                current.participants
                    .first { it.owner == second }
                    .pokemon.hp
            assertTrue(after > jolteon.hp)
            pvp.submit(second, match, b)
            assertEquals(
                after,
                pvp
                    .get(first, match)
                    .participants
                    .first { it.owner == second }
                    .pokemon.hp,
            )
            assertNotNull(
                saves
                    .find(second)!!
                    .state.pokemon
                    .single()
                    .ability,
            )
        }

        private fun state(pokemon: SavePokemon) =
            GameSaveState(serverAuthority = true, activeID = pokemon.id, pokemon = mutableListOf(pokemon))

        private fun pokemon(
            dex: Int,
            level: Int,
            moves: List<Int>,
        ): SavePokemon {
            val published = wild.active()
            val rules = catalog.active()
            val species = published.rules.species.first { it.dexNumber == dex }
            val nature = published.rules.natures.first()
            val ivs = MutableList(6) { 31 }
            val values = PokemonStats.calculate(species.baseStats, ivs, level, nature)
            require(
                moves.all { id ->
                    rules.rules
                        .species(dex)
                        .learnset
                        .any { it.moveId == id && it.level <= level }
                },
            )
            return SavePokemon(
                id = UUID.randomUUID().toString(),
                hp = values[0],
                progression = SaveProgression(profile = SaveProfile(species.name, level, (level * 100).toLong())),
                moves = moves.map { learning.learnedMove(rules.rules.move(it)) }.toMutableList(),
                serverStats = SaveIndividualStats(published.version, dex, ivs, nature.name, values.toMutableList(), species.captureRate),
                learning =
                    SaveLearning(
                        rules.version,
                        level,
                        dex,
                        rules.rules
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
            value: GameSaveState,
        ) {
            codec.validate(value)
            dsl
                .insertInto(
                    table("app_users"),
                ).columns(
                    field("id", SQLDataType.UUID),
                    field("provider_subject", SQLDataType.VARCHAR),
                    field("nickname", SQLDataType.VARCHAR),
                ).values(owner, owner.mostSignificantBits.toString(), "ability-$owner")
                .execute()
            dsl
                .insertInto(table("game_saves"))
                .columns(
                    field("user_id", SQLDataType.UUID),
                    field("version", SQLDataType.BIGINT),
                    field("schema_version", SQLDataType.INTEGER),
                    field("state", SQLDataType.JSONB),
                ).values(owner, 1L, 1, JSONB.valueOf(codec.encode(value)))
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
