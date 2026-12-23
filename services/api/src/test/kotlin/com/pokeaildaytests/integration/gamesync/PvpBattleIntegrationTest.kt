package com.pokeaildaytests.integration.gamesync

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.api.controller.PvpBattleController
import com.pokeailday.gamesync.api.request.CloudSaveRequest
import com.pokeailday.gamesync.api.request.CloudTradeRequest
import com.pokeailday.gamesync.api.request.PvpActionRequest
import com.pokeailday.gamesync.application.CloudProfileService
import com.pokeailday.gamesync.application.CloudTradeService
import com.pokeailday.gamesync.application.MoveLearningService
import com.pokeailday.gamesync.application.PokemonStats
import com.pokeailday.gamesync.application.PvpBattleService
import com.pokeailday.gamesync.application.PvpTurnResolver
import com.pokeailday.gamesync.domain.pvp.PvpCommand
import com.pokeailday.gamesync.domain.pvp.PvpMatch
import com.pokeailday.gamesync.domain.snapshot.CloudState
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveIndividualStats
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import com.pokeailday.gamesync.infrastructure.pvp.PvpRepository
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotCodec
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import com.pokeailday.identity.application.AccountDeletionService
import com.pokeailday.matchmaking.application.BattleInvitationService
import com.pokeailday.matchmaking.domain.InvitationStatus
import org.jooq.DSLContext
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotEquals
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.mockito.ArgumentMatchers.any
import org.mockito.Mockito.doAnswer
import org.mockito.Mockito.doThrow
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.http.MediaType
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post
import org.springframework.test.web.servlet.setup.MockMvcBuilders
import org.springframework.test.web.servlet.setup.StandaloneMockMvcBuilder
import org.springframework.transaction.support.TransactionSynchronization
import org.springframework.transaction.support.TransactionSynchronizationManager
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.server.ResponseStatusException
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import tools.jackson.databind.ObjectMapper
import java.time.Instant
import java.util.UUID
import java.util.concurrent.Callable
import java.util.concurrent.Executors

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(classes = [PokeAIldayApplication::class])
@ActiveProfiles("test")
class PvpBattleIntegrationTest
    @Autowired
    constructor(
        private val service: PvpBattleService,
        private val profiles: CloudProfileService,
        private val trades: CloudTradeService,
        private val matches: PvpRepository,
        private val saves: GameSaveRepository,
        private val catalog: BattleCatalog,
        private val wild: WildCatalog,
        private val learning: MoveLearningService,
        private val codec: GameSnapshotCodec,
        private val mapper: ObjectMapper,
        private val dsl: DSLContext,
        private val tx: TransactionTemplate,
        private val invitations: BattleInvitationService,
        private val deletion: AccountDeletionService,
        private val controller: PvpBattleController,
        private val authentication: DeviceSessionFilter,
    ) {
        @MockitoSpyBean lateinit var resolver: PvpTurnResolver

        private fun user(): UUID {
            val id = UUID.randomUUID()
            dsl.execute("INSERT INTO app_users(id,github_user_id,github_login) VALUES(?,?,?)", id, id.mostSignificantBits, "pvp-$id")
            val published = wild.active()
            val species = published.rules.species.first { it.dexNumber == 1 }
            val nature = published.rules.natures.first()
            val ivs = MutableList(6) { 15 }
            val stats = PokemonStats.calculate(species.baseStats, ivs, 20, nature)
            val p =
                SavePokemon(
                    UUID.randomUUID().toString(),
                    stats[0] / 2,
                    SaveProgression(profile = SaveProfile(species.name, 20, 2000)),
                    serverStats = SaveIndividualStats(published.version, 1, ivs, nature.name, stats.toMutableList(), species.captureRate),
                )
            learning.adopt(p)
            // Use a legal status move so tests can resolve many turns without a KO.
            p.moves = mutableListOf(learning.learnedMove(catalog.active().rules.move(45)))
            val state = GameSaveState(activeID = p.id, pokemon = mutableListOf(p), serverAuthority = true)
            state.inventory.stacks["potion"] = 3
            tx.executeWithoutResult {
                saves.lock(id)
                saves.save(id, 1, 1, state)
            }
            return id
        }

        private fun cloudUser(
            name: String = "Vaporeon",
            dex: Int = 134,
            held: String = "leftovers",
            moves: List<Int> = listOf(39),
        ): Pair<UUID, UUID> {
            val user = user()
            val pet = UUID.randomUUID()
            val nature =
                wild
                    .active()
                    .rules.natures
                    .first()
                    .name
            val slot =
                catalog
                    .active()
                    .rules
                    .species(1)
                    .abilities
                    .first()
                    .slot
            val slots = moves.joinToString { """{"moveId":$it,"power":9999}""" }
            val json =
                """
                {"pokemon":[{"id":"$pet","hp":10,"heldItem":"$held","ability":{"slot":$slot},
                 "progression":{"profile":{"speciesName":"$name","level":20,"experience":20}},
                 "serverStats":{"dexNumber":$dex,"ivs":[1,2,3,4,5,6],"nature":"$nature","values":[9999]},
                 "moves":[$slots]}],"activeID":"$pet","inventory":{"stacks":[]},"money":0,"encounterXP":0}
                """.trimIndent()
            profiles.put(user, CloudSaveRequest(0, 1, mapper.readValue(json, CloudState::class.java)))
            return user to pet
        }

        @Test fun `cloud starters can use ordinary moves and only supported slots enter combat`() {
            val rules = catalog.get(BattleCatalog.CLOUD_VERSION).rules
            for ((dex, move) in mapOf(1 to 33, 4 to 10, 7 to 33, 152 to 33, 155 to 33, 158 to 10)) {
                val starter = rules.species(dex)
                assertTrue(starter.learnset.any { it.moveId == move && it.level == 1 && rules.move(move).supported })
                assertTrue(rules.abilities.first { it.id == starter.abilities.first().abilityId }.supported)
            }
            val a = cloudUser("Cyndaquil", 155, moves = listOf(98, 92, 52)).first
            // Eevee's Growl and Surf taught by machine.
            val b = cloudUser(moves = listOf(45, 57)).first
            val before = profiles.read(a, null)
            val id = UUID.randomUUID()
            invitations.send(a, b, id)
            invitations.respond(b, id, InvitationStatus.ACCEPTED)
            val battle = service.get(a, id)
            val player = battle.participants.first { it.owner == a }
            val slots = player.pokemon.moves
            assertEquals(listOf(98, 92, 52), slots.map { it.moveId })
            assertEquals(false, slots[1].supported)
            assertEquals(0, slots[1].pp)
            assertThrows(ResponseStatusException::class.java) { service.submit(a, id, action(1).copy(moveSlot = 1)) }
            service.submit(a, id, action(1))
            service.submit(b, id, action(1).copy(moveSlot = 1))
            val after = service.get(a, id)
            assertTrue(after.turn == 2 || after.status == "FINISHED")
            assertEquals(before, profiles.read(a, null))
        }

        @Test fun `cloud match rebuilds stats and never consumes either adventure`() {
            val a = cloudUser().first
            val b = cloudUser().first
            val id = UUID.randomUUID()
            val before = profiles.read(a, null)
            invitations.send(a, b, id)
            invitations.respond(b, id, InvitationStatus.ACCEPTED)
            val battle = service.get(a, id)
            assertTrue(
                battle.participants.all {
                    it.pokemon.hp in 1..100 && it.pokemon.moves
                        .first()
                        .power != 9999
                },
            )
            assertThrows(ResponseStatusException::class.java) { service.submit(a, id, action(1, "ITEM", "potion")) }
            service.submit(a, id, action(1))
            service.submit(b, id, action(1))
            service.submit(a, id, action(2, "FORFEIT"))
            assertEquals("FINISHED", service.get(b, id).status)
            assertEquals(1, profiles.history(b).onlineWins)
            assertEquals(before, profiles.read(a, null))
            assertEquals(1L, profiles.read(b, null).version)
            assertEquals(1L, saves.find(a)!!.version)
        }

        @Test fun `trade confirms once handles evolution and prevents stale ownership on restore`() {
            val (a, first) = cloudUser("Onix", 95, "metal-coat")
            val (b, second) = cloudUser("Machoke", 67, "exp-share")
            val old = profiles.read(a, null)
            val key = UUID.randomUUID()
            trades.update(a, key, CloudTradeRequest("OFFER", b, first, 1))
            assertThrows(ResponseStatusException::class.java) { trades.get(UUID.randomUUID(), key) }
            trades.update(b, key, CloudTradeRequest("ACCEPT", pokemon = second, version = 1))
            assertThrows(ResponseStatusException::class.java) { trades.update(b, key, CloudTradeRequest("CONFIRM")) }
            repeat(2) { assertEquals("COMPLETED", trades.update(a, key, CloudTradeRequest("CONFIRM")).status) }
            val left = profiles.read(a, null)
            val right = profiles.read(b, null)
            assertEquals(2L, left.version)
            assertEquals(2L, right.version)
            assertEquals(second.toString(), left.state.activeID)
            val received = left.state.pokemon.single()
            val other = right.state.pokemon.single()
            assertEquals("Machamp", received.progression.pendingEvolution?.targetSpeciesName)
            assertEquals(null, received.heldItem)
            assertEquals("Steelix", other.progression.pendingEvolution?.targetSpeciesName)
            assertEquals("metal-coat", other.heldItem)
            assertEquals(
                "expShare",
                right.state.inventory
                    ?.stacks
                    ?.first(),
            )
            assertThrows(ResponseStatusException::class.java) { profiles.put(a, CloudSaveRequest(2, 1, old.state)) }
        }

        @Test fun `an offline edit invalidates an accepted trade without blocking either user`() {
            val (a, first) = cloudUser()
            val (b, second) = cloudUser()
            val key = UUID.randomUUID()
            trades.update(a, key, CloudTradeRequest("OFFER", b, first, 1))
            trades.update(b, key, CloudTradeRequest("ACCEPT", pokemon = second, version = 1))
            val state = profiles.read(b, null).state
            state.money = 10
            profiles.put(b, CloudSaveRequest(1, 1, state))
            assertEquals("STALE", trades.update(a, key, CloudTradeRequest("CONFIRM")).status)
            assertEquals(1L, profiles.read(a, null).version)
            assertEquals(2L, profiles.read(b, null).version)
        }

        private fun start(): PvpMatch {
            val a = user()
            val b = user()
            val id = UUID.randomUUID()
            tx.executeWithoutResult { service.start(id, a, b) }
            return matches.find(id)!!
        }

        private fun action(
            turn: Int,
            kind: String = "MOVE",
            item: String? = null,
        ) = PvpActionRequest(UUID.randomUUID(), turn, kind, if (kind == "MOVE") 0 else null, item)

        @Test fun `acceptance creates one resumable battle and hides seed and choices`() {
            val a = user()
            val b = user()
            val id = UUID.randomUUID()
            invitations.send(a, b, id)
            invitations.respond(b, id, InvitationStatus.ACCEPTED)
            invitations.respond(b, id, InvitationStatus.ACCEPTED)
            assertEquals(id, service.latest(a)!!.id)
            val request = action(1)
            val response = service.submit(a, id, request)
            assertTrue(response.participants.first { it.owner == a }.submitted)
            val json = mapper.writeValueAsString(response)
            assertTrue(
                mapper
                    .readTree(json)
                    .path("inventory")
                    .path("stacks")
                    .isObject,
            )
            assertFalse(json.contains(matches.find(id)!!.seed))
            assertFalse(json.contains(request.commandId.toString()))
            val stored = dsl.fetchOne("SELECT state::text FROM pvp_matches WHERE id = ?", id)!!.get(0, String::class.java)
            assertFalse(stored.contains(matches.find(id)!!.seed))
            assertThrows(ResponseStatusException::class.java) { service.get(UUID.randomUUID(), id) }
            val restored = mapper.readValue(mapper.writeValueAsBytes(matches.find(id)), PvpMatch::class.java)
            assertEquals(matches.find(id)!!.seed, restored.seed)
            assertEquals(1, restored.choices().size)
        }

        @Test fun `concurrent choices resolve once and replay cannot consume twice`() {
            val match = start()
            val a = match.participants[0].owner
            val b = match.participants[1].owner
            val item = action(1, "ITEM", "potion")
            val move = action(1)
            val executor = Executors.newFixedThreadPool(2)
            try {
                val tasks = listOf(Callable { service.submit(a, match.id, item) }, Callable { service.submit(b, match.id, move) })
                executor.invokeAll(tasks).forEach { it.get() }
            } finally {
                executor.shutdownNow()
            }
            assertEquals(2, service.get(a, match.id).turn)
            assertEquals(
                2,
                saves
                    .find(a)!!
                    .state.inventory.stacks["potion"],
            )
            val version = saves.find(a)!!.version
            service.submit(a, match.id, item)
            assertEquals(version, saves.find(a)!!.version)
            assertThrows(ResponseStatusException::class.java) { service.submit(a, match.id, item.copy(item = "superPotion")) }
            tx.executeWithoutResult { assertThrows(ResponseStatusException::class.java) { matches.requireAvailable(a) } }
            assertEquals(match.seedCommit, matches.find(match.id)!!.seedCommit)
        }

        @Test fun `failed later turn records error refunds earlier items and restores HP PP exactly once`() {
            val match = start()
            val a = match.participants[0].owner
            val b = match.participants[1].owner
            service.submit(a, match.id, action(1, "ITEM", "potion"))
            service.submit(b, match.id, action(1))
            assertEquals(
                2,
                saves
                    .find(a)!!
                    .state.inventory.stacks["potion"],
            )
            doThrow(IllegalStateException("injected failure")).`when`(resolver).resolve(
                any(PvpMatch::class.java) ?: match,
                any(Instant::class.java) ?: Instant.EPOCH,
            )
            service.submit(a, match.id, action(2))
            val result = service.submit(b, match.id, action(2))
            assertEquals("VOID", result.status)
            assertEquals("RESOLUTION_FAILED", result.failureCode)
            for (p in match.participants) {
                val state = saves.find(p.owner)!!.state
                assertEquals(3, state.inventory.stacks["potion"])
                assertEquals(p.original.hp, state.activePokemon()!!.hp)
                assertEquals(p.original.moves[0].pp, state.activePokemon()!!.moves[0].pp)
            }
            service.recoverPending()
            assertEquals(
                3,
                saves
                    .find(a)!!
                    .state.inventory.stacks["potion"],
            )
            assertEquals(1, dsl.fetchCount(dsl.selectFrom("pvp_failures").where("battle_id = ?", match.id)))
        }

        @Test fun `deadline and forfeit are normal results without refunds`() {
            val match = start()
            val a = match.participants[0].owner
            val b = match.participants[1].owner
            service.submit(a, match.id, action(1, "ITEM", "potion"))
            service.submit(b, match.id, action(1))
            service.submit(a, match.id, action(2))
            tx.executeWithoutResult {
                val row = matches.find(match.id, true)!!
                row.deadline = Instant.now().minusSeconds(1)
                matches.save(row)
            }
            service.recoverPending()
            assertEquals(a, service.get(a, match.id).winner)
            assertEquals("FINISHED", service.get(b, match.id).status)
            assertEquals(
                2,
                saves
                    .find(a)!!
                    .state.inventory.stacks["potion"],
            )
        }

        @Test fun `account deletion restores opponent and releases battle`() {
            val match = start()
            val a = match.participants[0].owner
            val b = match.participants[1].owner
            service.submit(a, match.id, action(1, "ITEM", "potion"))
            service.submit(b, match.id, action(1, "ITEM", "potion"))
            deletion.delete(AuthenticatedDevice(a, UUID.randomUUID(), UUID.randomUUID()))
            assertEquals(
                3,
                saves
                    .find(b)!!
                    .state.inventory.stacks["potion"],
            )
            assertEquals(null, matches.find(match.id))
        }

        @Test fun `turn RNG is reproducible and distinct per turn`() {
            assertEquals(PvpTurnResolver.turnSeed("fixed", 1), PvpTurnResolver.turnSeed("fixed", 1))
            assertNotEquals(PvpTurnResolver.turnSeed("fixed", 1), PvpTurnResolver.turnSeed("fixed", 2))
        }

        @Test fun `HTTP authenticates resumes validates actions and returns canonical inventory`() {
            val secured = MockMvcBuilders.standaloneSetup(controller).addFilters<StandaloneMockMvcBuilder>(authentication).build()
            assertEquals(
                401,
                secured
                    .perform(get("/v1/pvp/current"))
                    .andReturn()
                    .response.status,
            )
            val match = start()
            val owner = match.participants[0].owner
            val mvc = MockMvcBuilders.standaloneSetup(controller).build()
            val principal = AuthenticatedDevice(owner, UUID.randomUUID(), UUID.randomUUID())
            val snapshot =
                mvc
                    .perform(
                        get("/v1/pvp/current").requestAttr(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE, principal),
                    ).andReturn()
                    .response
            assertEquals(200, snapshot.status)
            assertEquals(match.id.toString(), mapper.readTree(snapshot.contentAsString).path("id").asText())
            val invalid =
                mvc
                    .perform(
                        post("/v1/pvp/${match.id}/actions")
                            .requestAttr(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE, principal)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(codec.serialize(action(1, "ITEM", "pokeBall"))),
                    ).andReturn()
                    .response
            assertEquals(422, invalid.status)
            assertEquals("ACTIVE", matches.find(match.id)!!.status)
            assertEquals(0, matches.find(match.id)!!.commands.size)
            val accepted =
                mvc
                    .perform(
                        post("/v1/pvp/${match.id}/actions")
                            .requestAttr(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE, principal)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(codec.serialize(action(1))),
                    ).andReturn()
                    .response
            assertEquals(200, accepted.status)
            assertEquals(
                3,
                mapper
                    .readTree(accepted.contentAsString)
                    .path("inventory")
                    .path("stacks")
                    .path("potion")
                    .asInt(),
            )
            assertEquals(
                200,
                mvc
                    .perform(
                        get("/v1/pvp/${match.id}")
                            .param("after", "0")
                            .requestAttr(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE, principal),
                    ).andReturn()
                    .response.status,
            )
        }

        @Test fun `failed compensation survives restart and retries without partial refund`() {
            val match = start()
            val a = match.participants[0].owner
            val b = match.participants[1].owner
            service.submit(a, match.id, action(1, "ITEM", "potion"))
            service.submit(b, match.id, action(1))
            val versions = listOf(saves.find(a)!!.version, saves.find(b)!!.version)
            dsl.execute(
                "ALTER TABLE game_saves ADD CONSTRAINT pvp_injected_failure CHECK (user_id <> '$a'::uuid OR version <= ${versions[0]}) NOT VALID",
            )
            try {
                tx.executeWithoutResult {
                    val row = matches.find(match.id, true)!!
                    row.failureCode = "RESOLUTION_FAILED"
                    matches.save(row)
                }
                assertThrows(RuntimeException::class.java) { service.get(a, match.id) }
                assertEquals("ACTIVE", matches.find(match.id)!!.status)
                assertEquals(versions, listOf(saves.find(a)!!.version, saves.find(b)!!.version))
            } finally {
                dsl.execute("ALTER TABLE game_saves DROP CONSTRAINT pvp_injected_failure")
            }
            service.recoverPending()
            assertEquals("VOID", service.get(a, match.id).status)
            assertEquals(
                3,
                saves
                    .find(a)!!
                    .state.inventory.stacks["potion"],
            )
            service.recoverPending()
            assertEquals(
                3,
                saves
                    .find(a)!!
                    .state.inventory.stacks["potion"],
            )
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

        @Test fun `commit failure rolls back both saves before compensating previous consumption`() {
            val match = start()
            val a = match.participants[0].owner
            val b = match.participants[1].owner
            service.submit(a, match.id, action(1, "ITEM", "potion"))
            service.submit(b, match.id, action(1))
            doAnswer { call ->
                call.callRealMethod()
                TransactionSynchronizationManager.registerSynchronization(
                    object : TransactionSynchronization {
                        override fun beforeCommit(readOnly: Boolean) {
                            error("injected commit failure")
                        }
                    },
                )
                null
            }.`when`(resolver).resolve(any(PvpMatch::class.java) ?: match, any(Instant::class.java) ?: Instant.EPOCH)
            service.submit(a, match.id, action(2, "ITEM", "potion"))
            service.submit(b, match.id, action(2))
            assertEquals("VOID", service.get(a, match.id).status)
            assertEquals(
                3,
                saves
                    .find(a)!!
                    .state.inventory.stacks["potion"],
            )
            assertEquals(
                match.participants[0].original.hp,
                saves
                    .find(a)!!
                    .state
                    .activePokemon()!!
                    .hp,
            )
            assertEquals(
                match.participants[1]
                    .original.moves[0]
                    .pp,
                saves
                    .find(b)!!
                    .state
                    .activePokemon()!!
                    .moves[0]
                    .pp,
            )
        }

        @Test fun `persisted commands reproduce identical combat after reconstruction`() {
            val match = start()
            val now = Instant.parse("2026-11-05T00:00:00Z")
            for (p in match.participants) {
                p.pokemon.moves = mutableListOf(learning.learnedMove(catalog.active().rules.move(33)))
                match.commands.add(PvpCommand(p.owner, action(1)))
            }
            val reconstructed = mapper.readValue(mapper.writeValueAsBytes(match), PvpMatch::class.java)
            resolver.resolve(match, now)
            resolver.resolve(reconstructed, now)
            assertEquals(codec.serialize(match.events), codec.serialize(reconstructed.events))
            assertEquals(match.participants.map { it.pokemon.hp }, reconstructed.participants.map { it.pokemon.hp })
        }
    }
