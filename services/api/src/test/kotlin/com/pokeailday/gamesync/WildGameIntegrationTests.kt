package com.pokeailday.gamesync

import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.gamesync.application.GamePolicyService
import com.pokeailday.gamesync.application.MoveLearningService
import com.pokeailday.gamesync.application.PokemonStats
import com.pokeaildaytests.support.pokemonSnapshot
import com.pokeaildaytests.support.snapshot
import com.pokeaildaytests.support.toWireJson
import org.jooq.DSLContext
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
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
import tools.jackson.databind.ObjectMapper
import tools.jackson.databind.node.ObjectNode
import java.util.UUID

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest
@ActiveProfiles("test")
class WildGameIntegrationTests
    @Autowired
    constructor(
        private val service: GameCommandService,
        private val catalog: WildCatalog,
        private val dsl: DSLContext,
        private val mapper: ObjectMapper,
        private val policy: GamePolicyService,
        private val learning: MoveLearningService,
        private val battleCatalog: BattleCatalog,
    ) {
        private fun owner(): UUID {
            val owner = UUID.randomUUID()
            val id = UUID.randomUUID().toString().uppercase()
            dsl.execute(
                "INSERT INTO game_saves(user_id, version, schema_version, state) VALUES (?, 1, 1, ?::jsonb)",
                owner,
                """{"activeID":"$id","pokemon":[{"id":"$id","hp":30,"progression":{"profile":{"speciesName":"Bulbasaur","level":10}},"moves":[{"name":"Tackle","power":40,"pp":35,"maxPP":35}]}],"money":3000,"inventory":{"stacks":["pokeBall",5]},"encounterXP":100,"earnedGymBadges":[]}""",
            )
            return owner
        }

        private fun plainBattle(owner: UUID) {
            val state =
                mapper.readTree(
                    dsl.fetchOne("SELECT state::text FROM game_saves WHERE user_id = ?", owner)!!.get(0, String::class.java),
                ) as ObjectNode
            val battle = state.path("battle") as ObjectNode
            val wild = battle.path("wild") as ObjectNode
            (wild.path("progression").path("profile") as ObjectNode).put("speciesName", "Rattata")
            val metadata = wild.path("serverStats") as ObjectNode
            val rules = catalog.get(metadata.path("catalogVersion").asString()).rules
            val species = rules.species.first { it.dexNumber == 19 }
            val nature = rules.natures.first { it.name == metadata.path("nature").asString() }
            val stats =
                PokemonStats.calculate(
                    species.baseStats,
                    metadata.path("ivs").toList().map { it.asInt() },
                    wild
                        .path("progression")
                        .path("profile")
                        .path("level")
                        .asInt(),
                    nature,
                )
            metadata.put("dexNumber", 19)
            metadata.put("captureRate", species.captureRate)
            metadata.set("values", mapper.readTree(mapper.writeValueAsString(stats)))
            wild.put("hp", stats[0])
            val typedWild = pokemonSnapshot(wild)
            learning.adopt(typedWild)
            wild.setAll(mapper.readTree(mapper.writeValueAsString(typedWild)) as ObjectNode)
            wild.set(
                "moves",
                mapper.readTree(mapper.writeValueAsString(listOf(learning.learnedMove(battleCatalog.active().rules.move(33))))),
            )
            battle.set("playerStages", mapper.readTree("""{"accuracy":6,"speed":6}"""))
            battle.set("opponentStages", mapper.readTree("""{"accuracy":6}"""))
            dsl.execute("UPDATE game_saves SET state = ?::jsonb WHERE user_id = ?", mapper.writeValueAsString(state), owner)
        }

        @Test fun `typed purchase and receipt preserve forward compatible save fields`() {
            val owner = owner()
            val raw =
                mapper.readTree(
                    dsl.fetchOne("SELECT state::text FROM game_saves WHERE user_id = ?", owner)!!.get(0, String::class.java),
                ) as ObjectNode
            raw.put("futureSave", "preserved")
            (raw.path("pokemon")[0] as ObjectNode).put("futurePokemon", "preserved")
            (raw.path("pokemon")[0].path("moves")[0] as ObjectNode).put("futureMove", "preserved")
            (raw.path("inventory") as ObjectNode).put("futureInventory", "preserved")
            dsl.execute("UPDATE game_saves SET state = ?::jsonb WHERE user_id = ?", mapper.writeValueAsString(raw), owner)
            val command = GameCommandRequest(UUID.randomUUID(), 1, "purchase", "pokeBall")
            val result = service.execute(owner, command)
            assertEquals("preserved", result.state.extraProperties()["futureSave"])
            assertEquals("preserved", result.state.pokemon[0].extraProperties()["futurePokemon"])
            assertEquals(
                "preserved",
                result.state.pokemon[0]
                    .moves
                    .first { it.name == "Tackle" }
                    .extraProperties()["futureMove"],
            )
            assertEquals("preserved", result.state.inventory.extraProperties()["futureInventory"])
            assertEquals(result, service.execute(owner, command))
        }

        @Test fun `catalog covers every species and reverses later generation buffs`() {
            val rules = catalog.active().rules
            assertEquals(-2, rules.encounterScaling!!.levelOffsetMinimum)
            assertEquals(151, rules.species.size)
            assertEquals(80, rules.species.first { it.dexNumber == 12 }.baseStats[3])
            assertEquals(30, rules.species.first { it.dexNumber == 25 }.baseStats[2])
            assertEquals(25, rules.natures.size)
            assertEquals(3, rules.balls.size)
        }

        @Test fun `encounter command scales from whole party instead of active Pokemon`() {
            val owner = owner()
            val state =
                mapper.readTree(
                    dsl.fetchOne("SELECT state::text FROM game_saves WHERE user_id = ?", owner)!!.get(0, String::class.java),
                ) as ObjectNode
            val party =
                listOf(1 to 2, 21 to 10, 100 to 30).map { (level, iv) ->
                    val member =
                        mapper.readTree(
                            mapper.writeValueAsString(state.path("pokemon")[0]),
                        ) as ObjectNode
                    member.put("id", UUID.randomUUID().toString().uppercase())
                    (member.path("progression").path("profile") as ObjectNode).put("level", level)
                    member.set(
                        "serverStats",
                        mapper.readTree(
                            mapper.writeValueAsString(
                                mapOf(
                                    "catalogVersion" to catalog.active().version,
                                    "dexNumber" to 1,
                                    "nature" to "hardy",
                                    "ivs" to List(6) { iv },
                                    "values" to List(6) { 30 },
                                    "captureRate" to 45,
                                ),
                            ),
                        ),
                    )
                    member
                }
            state.set("pokemon", mapper.readTree(mapper.writeValueAsString(party)))
            state.put("activeID", party.first().path("id").asString())
            dsl.execute("UPDATE game_saves SET state = ?::jsonb WHERE user_id = ?", mapper.writeValueAsString(state), owner)
            val result = service.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "encounter"))
            val wild =
                result.state
                    .toWireJson()
                    .path("pendingEncounter")
                    .path("pokemon")
            assertTrue(
                wild
                    .path("progression")
                    .path("profile")
                    .path("level")
                    .asInt() in 19..23,
            )
            assertTrue(wild.path("serverStats").path("ivs").all { it.asInt() in 5..15 })
        }

        @Test fun `purchase retries consume money once and reject argument reuse and stale versions`() {
            val owner = owner()
            val command = GameCommandRequest(UUID.randomUUID(), 1, "purchase", "pokeBall")
            val result = service.execute(owner, command)
            assertEquals(
                2800,
                result.state
                    .toWireJson()
                    .path("money")
                    .asInt(),
            )
            assertEquals(result, service.execute(owner, command))
            assertThrows(ResponseStatusException::class.java) { service.execute(owner, command.copy(item = "greatBall")) }
            assertThrows(GameCommandConflict::class.java) { service.execute(owner, command.copy(commandId = UUID.randomUUID())) }
        }

        @Test fun `encounter IVs survive retries battle and persisted reads and cannot be replaced by save`() {
            val owner = owner()
            val command = GameCommandRequest(UUID.randomUUID(), 1, "encounter")
            val first = service.execute(owner, command)
            val wild =
                first.state
                    .toWireJson()
                    .path("pendingEncounter")
                    .path("pokemon")
            val ivs = wild.path("serverStats").path("ivs")
            assertEquals(6, ivs.size())
            assertTrue(ivs.all { it.asInt() in 0..31 })
            assertEquals(first, service.execute(owner, command))
            val battle = service.execute(owner, GameCommandRequest(UUID.randomUUID(), first.version, "startBattle"))
            assertEquals(
                wild,
                battle.state
                    .toWireJson()
                    .path("battle")
                    .path("wild"),
            )
            val forged = mapper.readTree(mapper.writeValueAsString(battle.state)) as ObjectNode
            forged.put("money", 999999)
            assertThrows(ResponseStatusException::class.java) { policy.validateSave(snapshot(forged), battle.state) }
            val saved =
                mapper.readTree(
                    dsl.fetchOne("SELECT state::text FROM game_saves WHERE user_id = ?", owner)!!.get(0, String::class.java),
                )
            assertEquals(
                ivs,
                saved
                    .path("battle")
                    .path("wild")
                    .path("serverStats")
                    .path("ivs"),
            )
        }

        @Test fun `successful capture preserves individual and full party requires releasing one Pokemon`() {
            val original = catalog.active()
            val testVersion = "capture-test-${UUID.randomUUID()}"
            val guaranteed =
                original.rules.copy(
                    species =
                        original.rules.species.map {
                            it.copy(
                                encounterWeight =
                                    if (it.dexNumber ==
                                        129
                                    ) {
                                        1
                                    } else {
                                        0
                                    },
                                captureRate = 255,
                            )
                        },
                    balls = original.rules.balls.map { it.copy(multiplierTenths = 100) },
                )
            dsl.execute(
                "INSERT INTO rulesets(version, category, definition) VALUES (?, 'wild-pokemon', ?::jsonb)",
                testVersion,
                mapper.writeValueAsString(guaranteed),
            )
            dsl.execute(
                "UPDATE service_metadata SET value = ?::jsonb WHERE metadata_key = 'active-wild-ruleset'",
                """{"version":"$testVersion"}""",
            )
            try {
                val owner = owner()
                val initial =
                    mapper.readTree(
                        dsl.fetchOne("SELECT state::text FROM game_saves WHERE user_id = ?", owner)!!.get(0, String::class.java),
                    )
                val party =
                    List(6) {
                        val member =
                            mapper.readTree(
                                mapper.writeValueAsString(initial.path("pokemon")[0]),
                            ) as ObjectNode
                        member.put("id", UUID.randomUUID().toString().uppercase())
                        member
                    }
                dsl.execute(
                    "UPDATE game_saves SET state = jsonb_set(state, '{pokemon}', ?::jsonb) WHERE user_id = ?",
                    mapper.writeValueAsString(party),
                    owner,
                )
                dsl.execute(
                    "UPDATE game_saves SET state = jsonb_set(state, '{activeID}', state->'pokemon'->0->'id') WHERE user_id = ?",
                    owner,
                )
                val encounter = service.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "encounter"))
                val wild =
                    encounter.state
                        .toWireJson()
                        .path("pendingEncounter")
                        .path("pokemon")
                val battle = service.execute(owner, GameCommandRequest(UUID.randomUUID(), encounter.version, "startBattle"))
                val captureCommand = GameCommandRequest(UUID.randomUUID(), battle.version, "capture", "pokeBall")
                val capture = service.execute(owner, captureCommand)
                assertEquals(
                    6,
                    capture.state
                        .toWireJson()
                        .path("pokemon")
                        .size(),
                )
                assertEquals(wild, capture.state.toWireJson().path("pendingCapturedPokemon"))
                assertEquals(capture, service.execute(owner, captureCommand))
                val animation = capture.presentation!!
                assertEquals(captureCommand.commandId, animation.id)
                assertEquals("capture", animation.events.single().kind)
                assertEquals(4, animation.events.single().shakes)
                assertEquals(true, animation.events.single().caught)
                assertEquals(wild.path("id"), animation.opponent.toWireJson().path("id"))
                val releaseId =
                    UUID.fromString(
                        capture.state
                            .toWireJson()
                            .path("pokemon")[0]
                            .path("id")
                            .asString(),
                    )
                val released =
                    service.execute(
                        owner,
                        GameCommandRequest(UUID.randomUUID(), capture.version, "release", pokemonId = releaseId),
                    )
                assertEquals(
                    6,
                    released.state
                        .toWireJson()
                        .path("pokemon")
                        .size(),
                )
                assertEquals(
                    wild,
                    released.state
                        .toWireJson()
                        .path("pokemon")
                        .last(),
                )
                assertTrue(
                    released.state
                        .toWireJson()
                        .path("pendingCapturedPokemon")
                        .isMissingNode,
                )
            } finally {
                dsl.execute(
                    "UPDATE service_metadata SET value = ?::jsonb WHERE metadata_key = 'active-wild-ruleset'",
                    """{"version":"${original.version}"}""",
                )
            }
        }

        @Test fun `attack presentation survives final KO and is identical on receipt retry`() {
            val owner = owner()
            val encounter = service.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "encounter"))
            val battle = service.execute(owner, GameCommandRequest(UUID.randomUUID(), encounter.version, "startBattle"))
            plainBattle(owner)
            dsl.execute("UPDATE game_saves SET state = jsonb_set(state, '{battle,wild,hp}', '1'::jsonb) WHERE user_id = ?", owner)
            val command = GameCommandRequest(UUID.randomUUID(), battle.version, "strike", "0")
            val result = service.execute(owner, command)
            val presentation = result.presentation!!
            assertEquals(listOf("move", "faint"), presentation.events.map { it.kind })
            assertEquals("player", presentation.events[0].side)
            assertEquals("opponent", presentation.events[1].side)
            assertEquals(1, presentation.events[0].hpBefore)
            assertEquals(0, presentation.events[0].hpAfter)
            assertEquals(
                1,
                presentation.opponent
                    .toWireJson()
                    .path("hp")
                    .asInt(),
            )
            assertTrue(
                result.state
                    .toWireJson()
                    .path("battle")
                    .isMissingNode,
            )
            assertTrue(
                result.state
                    .toWireJson()
                    .path("presentation")
                    .isMissingNode,
            )
            assertEquals(result, service.execute(owner, command))
        }

        @Test fun `stat technique is followed by counterattack with authoritative HP`() {
            val owner = owner()
            val encounter = service.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "encounter"))
            val battle = service.execute(owner, GameCommandRequest(UUID.randomUUID(), encounter.version, "startBattle"))
            plainBattle(owner)
            val growl =
                battle.state
                    .toWireJson()
                    .path("pokemon")[0]
                    .path("moves")
                    .toList()
                    .indexOfFirst { it.path("moveId").asInt() == 45 }
            val result = service.execute(owner, GameCommandRequest(UUID.randomUUID(), battle.version, "strike", growl.toString()))
            val events = result.presentation!!.events
            assertEquals("stat", events[0].kind)
            assertEquals("opponent", events[0].side)
            assertEquals("opponent", events[1].side)
            assertEquals("move", events[1].kind)
            assertEquals(
                result.state
                    .toWireJson()
                    .path("pokemon")[0]
                    .path("hp")
                    .asInt(),
                events[1].hpAfter,
            )
        }

        @Test fun `failed capture reports exact checks before the opponent attacks`() {
            val original = catalog.active()
            val version = "animation-test-${UUID.randomUUID()}"
            val rules =
                original.rules.copy(
                    species = original.rules.species.map { it.copy(captureRate = 1) },
                    balls = original.rules.balls.map { it.copy(multiplierTenths = 1) },
                )
            dsl.execute(
                "INSERT INTO rulesets(version, category, definition) VALUES (?, 'wild-pokemon', ?::jsonb)",
                version,
                mapper.writeValueAsString(rules),
            )
            dsl.execute(
                "UPDATE service_metadata SET value = ?::jsonb WHERE metadata_key = 'active-wild-ruleset'",
                """{"version":"$version"}""",
            )
            try {
                val owner = owner()
                val encounter = service.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "encounter"))
                val battle = service.execute(owner, GameCommandRequest(UUID.randomUUID(), encounter.version, "startBattle"))
                plainBattle(owner)
                val result = service.execute(owner, GameCommandRequest(UUID.randomUUID(), battle.version, "capture", "pokeBall"))
                val events = result.presentation!!.events
                assertEquals("capture", events[0].kind)
                assertEquals(0, events[0].shakes)
                assertEquals(false, events[0].caught)
                assertEquals("move", events[1].kind)
                assertEquals("opponent", events[1].side)
            } finally {
                dsl.execute(
                    "UPDATE service_metadata SET value = ?::jsonb WHERE metadata_key = 'active-wild-ruleset'",
                    """{"version":"${original.version}"}""",
                )
            }
        }

        @Test fun `recovery animation precedes counterattack without changing turn policy`() {
            val owner = owner()
            val encounter = service.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "encounter"))
            val battle = service.execute(owner, GameCommandRequest(UUID.randomUUID(), encounter.version, "startBattle"))
            plainBattle(owner)
            dsl.execute(
                "UPDATE game_saves SET state = jsonb_set(jsonb_set(state, '{pokemon,0,hp}', '20'::jsonb), '{inventory,stacks}', '[\"potion\",1]'::jsonb) WHERE user_id = ?",
                owner,
            )
            val result = service.execute(owner, GameCommandRequest(UUID.randomUUID(), battle.version, "useItem", "potion"))
            val events = result.presentation!!.events
            assertEquals("recovery", events[0].kind)
            assertEquals(20, events[0].hpBefore)
            assertEquals(40, events[0].hpAfter)
            assertEquals("move", events[1].kind)
            assertEquals(40, events[1].hpBefore)
        }

        @Test fun `medicine targets owned bench member and ineffective use consumes nothing`() {
            val owner = owner()
            val state =
                mapper.readTree(
                    dsl.fetchOne("SELECT state::text FROM game_saves WHERE user_id = ?", owner)!!.get(0, String::class.java),
                ) as ObjectNode
            val active = state.path("pokemon")[0]
            val bench = mapper.readTree(mapper.writeValueAsString(active)) as ObjectNode
            val benchId = UUID.randomUUID()
            bench.put("id", benchId.toString().uppercase())
            bench.put("hp", 10)
            state.set("pokemon", mapper.readTree(mapper.writeValueAsString(listOf(active, bench))))
            state.set("inventory", mapper.readTree("""{"stacks":["potion",2]}"""))
            dsl.execute("UPDATE game_saves SET state = ?::jsonb WHERE user_id = ?", mapper.writeValueAsString(state), owner)
            val preview = service.recoveryOptions(owner, "potion")
            assertTrue(preview.targets.first { it.pokemonId.equals(benchId.toString(), true) }.canUse)
            val command = GameCommandRequest(UUID.randomUUID(), 1, "useItem", "potion", benchId)
            val healed = service.execute(owner, command)
            assertEquals(
                30,
                healed.state
                    .toWireJson()
                    .path("pokemon")[0]
                    .path("hp")
                    .asInt(),
            )
            assertEquals(
                30,
                healed.state
                    .toWireJson()
                    .path("pokemon")[1]
                    .path("hp")
                    .asInt(),
            )
            assertEquals(
                1,
                healed.state
                    .toWireJson()
                    .path("inventory")
                    .path("stacks")[1]
                    .asInt(),
            )
            assertEquals(healed, service.execute(owner, command))
            assertThrows(ResponseStatusException::class.java) {
                service.execute(
                    owner,
                    command.copy(commandId = UUID.randomUUID(), expectedVersion = healed.version, pokemonId = UUID.randomUUID()),
                )
            }
            dsl.execute("UPDATE game_saves SET state = jsonb_set(state, '{pokemon,1,hp}', '40'::jsonb) WHERE user_id = ?", owner)
            val full = service.recoveryOptions(owner, "potion").targets.first { it.pokemonId.equals(benchId.toString(), true) }
            assertFalse(full.canUse)
            assertEquals("FULL_HP", full.reason)
            assertThrows(ResponseStatusException::class.java) {
                service.execute(owner, command.copy(commandId = UUID.randomUUID(), expectedVersion = healed.version))
            }
            val saved =
                mapper.readTree(
                    dsl.fetchOne("SELECT state::text FROM game_saves WHERE user_id = ?", owner)!!.get(0, String::class.java),
                )
            assertEquals(1, saved.path("inventory").path("stacks")[1].asInt())
            dsl.execute("UPDATE game_saves SET state = jsonb_set(state, '{pokemon,1,hp}', '10'::jsonb) WHERE user_id = ?", owner)
            val encounter = service.execute(owner, GameCommandRequest(UUID.randomUUID(), healed.version, "encounter"))
            val battle = service.execute(owner, GameCommandRequest(UUID.randomUUID(), encounter.version, "startBattle"))
            plainBattle(owner)
            val battleHeal = service.execute(owner, GameCommandRequest(UUID.randomUUID(), battle.version, "useItem", "potion", benchId))
            assertEquals(
                30,
                battleHeal.state
                    .toWireJson()
                    .path("pokemon")[1]
                    .path("hp")
                    .asInt(),
            )
            assertTrue(
                battleHeal.state
                    .toWireJson()
                    .path("pokemon")[0]
                    .path("hp")
                    .asInt() < 30,
            )
            assertEquals(
                0,
                battleHeal.state
                    .toWireJson()
                    .path("inventory")
                    .path("stacks")
                    .size(),
            )
        }

        @Test fun `status and PP medicine change only selected owned member and move`() {
            val owner = owner()
            val adopted = service.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "refreshLearning"))
            val state =
                mapper.readTree(
                    dsl.fetchOne("SELECT state::text FROM game_saves WHERE user_id = ?", owner)!!.get(0, String::class.java),
                ) as ObjectNode
            val active = state.path("pokemon")[0]
            val bench = mapper.readTree(mapper.writeValueAsString(active)) as ObjectNode
            val benchId = UUID.randomUUID()
            bench.put("id", benchId.toString().uppercase())
            bench.put("status", "poison")
            bench.set("moves", mapper.readTree(mapper.writeValueAsString(active.path("moves").toList().take(2))))
            (bench.path("moves")[1] as ObjectNode).put("pp", 0)
            state.set("pokemon", mapper.readTree(mapper.writeValueAsString(listOf(active, bench))))
            state.set("inventory", mapper.readTree("""{"stacks":["antidote",1,"ether",1]}"""))
            dsl.execute("UPDATE game_saves SET state = ?::jsonb WHERE user_id = ?", mapper.writeValueAsString(state), owner)
            val cured = service.execute(owner, GameCommandRequest(UUID.randomUUID(), adopted.version, "useItem", "antidote", benchId))
            assertTrue(
                cured.state
                    .toWireJson()
                    .path("pokemon")[1]
                    .path("status")
                    .isMissingNode,
            )
            assertEquals(active, cured.state.toWireJson().path("pokemon")[0])
            val restored = service.execute(owner, GameCommandRequest(UUID.randomUUID(), cured.version, "useItem", "ether", benchId, 1))
            assertEquals(
                35,
                restored.state
                    .toWireJson()
                    .path("pokemon")[1]
                    .path("moves")[0]
                    .path("pp")
                    .asInt(),
            )
            assertEquals(
                10,
                restored.state
                    .toWireJson()
                    .path("pokemon")[1]
                    .path("moves")[1]
                    .path("pp")
                    .asInt(),
            )
            assertEquals(active, restored.state.toWireJson().path("pokemon")[0])
            assertEquals(
                0,
                restored.state
                    .toWireJson()
                    .path("inventory")
                    .path("stacks")
                    .size(),
            )
        }

        @Test fun `HGSS catalog restores old power typing learnsets and steel resistances`() {
            val rules = battleCatalog.active().rules
            assertEquals(151, rules.species.size)
            assertEquals(371, rules.moves.size)
            assertEquals(2008, rules.species.sumOf { it.learnset.size })
            assertEquals(35, rules.move(33).power)
            assertEquals(95, rules.move(33).accuracy)
            assertEquals(listOf("normal"), rules.species(35).types)
            assertEquals(50, rules.effectiveness("ghost", listOf("steel")))
            assertEquals(50, rules.effectiveness("dark", listOf("steel")))
            assertEquals(400, rules.effectiveness("rock", rules.species(6).types))
            assertEquals(0, rules.effectiveness("electric", rules.species(111).types))
            assertEquals(
                1,
                rules
                    .move(81)
                    .statChanges
                    .single()
                    .change * -1,
            )
            assertEquals(
                "special-attack",
                rules
                    .move(74)
                    .statChanges
                    .single()
                    .stat,
            )
            assertEquals(
                1,
                rules
                    .move(107)
                    .statChanges
                    .single()
                    .change,
            )
            assertTrue(rules.species(6).learnset.any { it.level == 36 && it.moveId == 17 })
        }

        @Test fun `multi level learning queues four slot choices and persists decline retry and replacement`() {
            val owner = owner()
            dsl.execute(
                "UPDATE game_saves SET state = jsonb_set(state, '{pokemon,0,progression,profile,level}', '5'::jsonb) WHERE user_id = ?",
                owner,
            )
            val adopted = service.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "refreshLearning"))
            assertEquals(
                2,
                adopted.state
                    .toWireJson()
                    .path("pokemon")[0]
                    .path("moves")
                    .size(),
            )
            dsl.execute(
                "UPDATE game_saves SET state = jsonb_set(state, '{pokemon,0,progression,profile,level}', '50'::jsonb) WHERE user_id = ?",
                owner,
            )
            val refreshed = service.execute(owner, GameCommandRequest(UUID.randomUUID(), adopted.version, "refreshLearning"))
            val pokemon = refreshed.state.toWireJson().path("pokemon")[0]
            val pending = pokemon.path("learning").path("pending")
            assertEquals(4, pokemon.path("moves").size())
            assertTrue(pending.size() > 2)
            val pokemonID = UUID.fromString(pokemon.path("id").asString())
            val decline =
                GameCommandRequest(UUID.randomUUID(), refreshed.version, "learnMove", pending[0].path("moveId").asString(), pokemonID, -1)
            val declined = service.execute(owner, decline)
            assertEquals(declined, service.execute(owner, decline))
            assertEquals(
                pending.size() - 1,
                declined.state
                    .toWireJson()
                    .path("pokemon")[0]
                    .path("learning")
                    .path("pending")
                    .size(),
            )
            assertThrows(ResponseStatusException::class.java) {
                service.execute(owner, decline.copy(commandId = UUID.randomUUID(), expectedVersion = declined.version))
            }
            val next = pending[1].path("moveId").asInt()
            val learned =
                service.execute(
                    owner,
                    GameCommandRequest(UUID.randomUUID(), declined.version, "learnMove", next.toString(), pokemonID, 0),
                )
            assertEquals(
                next,
                learned.state
                    .toWireJson()
                    .path("pokemon")[0]
                    .path("moves")[0]
                    .path("moveId")
                    .asInt(),
            )
            assertEquals(
                4,
                learned.state
                    .toWireJson()
                    .path("pokemon")[0]
                    .path("moves")
                    .size(),
            )
            val again = service.execute(owner, GameCommandRequest(UUID.randomUUID(), learned.version, "refreshLearning"))
            assertEquals(
                learned.state
                    .toWireJson()
                    .path("pokemon")[0]
                    .path("learning"),
                again.state
                    .toWireJson()
                    .path("pokemon")[0]
                    .path("learning"),
            )
        }

        @Test fun `client cannot forge learned moves or learning queue and foreign choices fail`() {
            val owner = owner()
            val adopted = service.execute(owner, GameCommandRequest(UUID.randomUUID(), 1, "refreshLearning"))
            val forged = mapper.readTree(mapper.writeValueAsString(adopted.state)) as ObjectNode
            (forged.path("pokemon")[0].path("moves")[0] as ObjectNode).put("power", 9999)
            assertThrows(ResponseStatusException::class.java) { policy.validateSave(snapshot(forged), adopted.state) }
            val forgedQueue = mapper.readTree(mapper.writeValueAsString(adopted.state)) as ObjectNode
            (forgedQueue.path("pokemon")[0].path("learning") as ObjectNode).put("level", 100)
            assertThrows(ResponseStatusException::class.java) { policy.validateSave(snapshot(forgedQueue), adopted.state) }
            assertThrows(ResponseStatusException::class.java) {
                service.execute(owner, GameCommandRequest(UUID.randomUUID(), adopted.version, "learnMove", "33", UUID.randomUUID(), 0))
            }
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
