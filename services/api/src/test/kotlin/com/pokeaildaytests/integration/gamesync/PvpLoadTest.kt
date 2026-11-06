package com.pokeaildaytests.integration.gamesync

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.application.MoveLearningService
import com.pokeailday.gamesync.application.PokemonStats
import com.pokeailday.gamesync.application.PvpBattleService
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveIndividualStats
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import com.pokeailday.gamesync.infrastructure.GameSaveRepository
import com.pokeailday.identity.DeviceSessionFilter
import org.jooq.DSLContext
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.test.web.server.LocalServerPort
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.transaction.support.TransactionTemplate
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import tools.jackson.databind.ObjectMapper
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.nio.file.Files
import java.nio.file.Path
import java.sql.DriverManager
import java.time.Duration
import java.time.Instant
import java.util.UUID
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.Executors
import kotlin.math.ceil

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(classes = [PokeAIldayApplication::class], webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ActiveProfiles("test")
@EnabledIfEnvironmentVariable(named = "PVP_LOAD_TEST", matches = "true")
class PvpLoadTest
    @Autowired
    constructor(
        private val service: PvpBattleService,
        private val saves: GameSaveRepository,
        private val catalog: BattleCatalog,
        private val wild: WildCatalog,
        private val learning: MoveLearningService,
        private val mapper: ObjectMapper,
        private val dsl: DSLContext,
        private val tx: TransactionTemplate,
    ) {
        @LocalServerPort private var port: Int = 0
        private val userCount = (System.getenv("PVP_LOAD_USERS") ?: "1000").toInt()
        private val durationSeconds = (System.getenv("PVP_LOAD_SECONDS") ?: "60").toInt()

        private data class Player(
            val battle: UUID,
            val token: String,
        )

        private data class Sample(
            val kind: String,
            val ms: Double,
            val status: Int,
        )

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

        @Test
        fun `paired players battle over authenticated HTTP`() {
            require(userCount >= 2 && userCount % 2 == 0)
            require(durationSeconds >= 2 && durationSeconds % 2 == 0)
            val players = mutableListOf<Player>()
            // Setup is excluded from latency measurements; only this disposable database is used.
            repeat(userCount / 2) {
                val owners = listOf(user(), user())
                val battle = UUID.randomUUID()
                service.start(battle, owners[0], owners[1])
                owners.forEach { owner ->
                    val token = UUID.randomUUID().toString()
                    dsl.execute(
                        "INSERT INTO device_sessions(id,user_id,device_id,device_name,token_hash,expires_at) VALUES(?,?,?,'load-test',?,now()+interval '1 hour')",
                        UUID.randomUUID(),
                        owner,
                        UUID.randomUUID(),
                        DeviceSessionFilter.sha256(token),
                    )
                    players.add(Player(battle, token))
                }
            }
            val samples = ConcurrentLinkedQueue<Sample>()
            val failures = ConcurrentLinkedQueue<String>()
            val lag = ConcurrentLinkedQueue<Double>()
            val clients = List(10) { HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(10)).build() }

            fun request(
                player: Player,
                index: Int,
                body: String? = null,
            ): String? {
                val kind = if (body == null) "poll" else "action"
                val suffix = if (body == null) "" else "/actions"
                val builder =
                    HttpRequest
                        .newBuilder(URI("http://127.0.0.1:$port/v1/pvp/${player.battle}$suffix"))
                        .header("Authorization", "Bearer ${player.token}")
                        .timeout(Duration.ofSeconds(30))
                if (body != null) builder.header("Content-Type", "application/json").POST(HttpRequest.BodyPublishers.ofString(body))
                val start = System.nanoTime()
                return try {
                    val response = clients[index % clients.size].send(builder.build(), HttpResponse.BodyHandlers.ofString())
                    samples.add(Sample(kind, (System.nanoTime() - start) / 1e6, response.statusCode()))
                    if (response.statusCode() != 200) {
                        failures.add("$kind HTTP ${response.statusCode()}")
                        null
                    } else {
                        response.body()
                    }
                } catch (e: Exception) {
                    samples.add(Sample(kind, (System.nanoTime() - start) / 1e6, 0))
                    failures.add("$kind ${e.javaClass.simpleName}")
                    null
                }
            }
            // Warm HTTP/JIT paths before the measured phase.
            players.take(20).forEachIndexed { index, player -> request(player, index) }
            samples.clear()
            failures.clear()
            // Starting all 500 battles can take time. Reset test-only deadlines together.
            dsl.execute(
                "UPDATE pvp_matches SET state = jsonb_set(state, '{deadline}', ?::jsonb), next_check_at = now()+interval '60 seconds'",
                mapper.writeValueAsString(Instant.now().plusSeconds(60)),
            )
            val start = System.nanoTime() + 1_000_000_000L
            Executors.newVirtualThreadPerTaskExecutor().use { executor ->
                val futures =
                    players.mapIndexed { index, player ->
                        executor.submit {
                            var lastTurn = 0
                            var nextAction = start
                            repeat(durationSeconds / 2) { tick ->
                                if (System.nanoTime() >= start + durationSeconds * 1_000_000_000L) return@repeat
                                val due = start + tick * 2_000_000_000L + index * 2_000_000_000L / userCount
                                val remaining = due - System.nanoTime()
                                if (remaining > 0) Thread.sleep(Duration.ofNanos(remaining))
                                lag.add(((System.nanoTime() - due) / 1e6).coerceAtLeast(0.0))
                                val json = request(player, index) ?: return@repeat
                                val state = mapper.readTree(json)
                                if (state.path("status").asText() != "ACTIVE") {
                                    failures.add("non-active ${state.path("status").asText()}")
                                    return@repeat
                                }
                                val turn = state.path("turn").asInt()
                                if (turn > lastTurn && System.nanoTime() >= nextAction &&
                                    System.nanoTime() < start + durationSeconds * 1_000_000_000L
                                ) {
                                    val body = """{"commandId":"${UUID.randomUUID()}","turn":$turn,"kind":"MOVE","moveSlot":0}"""
                                    if (request(player, index, body) != null) lastTurn = turn
                                    nextAction = System.nanoTime() + 6_000_000_000L
                                }
                            }
                        }
                    }
                futures.forEach { it.get() }
            }
            val elapsed = (System.nanoTime() - start) / 1e9

            fun distribution(values: List<Double>): Map<String, Any> {
                val sorted = values.sorted()

                fun p(q: Double) = sorted[(ceil(sorted.size * q).toInt() - 1).coerceAtLeast(0)]
                return if (sorted.isEmpty()) {
                    mapOf("count" to 0)
                } else {
                    mapOf(
                        "count" to sorted.size,
                        "p50_ms" to p(.50),
                        "p95_ms" to p(.95),
                        "p99_ms" to p(.99),
                        "max_ms" to sorted.last(),
                    )
                }
            }
            // Observe independently: an exhausted application pool must not block result collection.
            val finalMatches = mutableListOf<Pair<String, Int>>()
            DriverManager.getConnection(postgres.jdbcUrl, postgres.username, postgres.password).use { connection ->
                connection.createStatement().use { statement ->
                    statement.queryTimeout = 5
                    statement.executeQuery("SELECT status, (state->>'turn')::int FROM pvp_matches").use { rows ->
                        while (rows.next()) finalMatches.add(rows.getString(1) to rows.getInt(2))
                    }
                }
            }
            val latency = listOf("poll", "action").associateWith { kind -> distribution(samples.filter { it.kind == kind }.map { it.ms }) }
            val errorRate = samples.count { it.status != 200 }.toDouble() / samples.size.coerceAtLeast(1)
            val sloPassed =
                latency.values.all { (it["count"] as Int) > 0 && (it["p95_ms"] as Double) <= 500 && (it["p99_ms"] as Double) <= 1000 } &&
                    errorRate < .001
            val result =
                mapOf(
                    "players" to userCount,
                    "battles" to userCount / 2,
                    "elapsed_seconds" to elapsed,
                    "requests_per_second" to samples.size / elapsed,
                    "latency" to latency,
                    "error_rate" to errorRate,
                    "slo_passed" to sloPassed,
                    "target_poll_count" to userCount * durationSeconds / 2,
                    "duration_seconds" to durationSeconds,
                    "available_processors" to Runtime.getRuntime().availableProcessors(),
                    "final_statuses" to finalMatches.groupingBy { it.first }.eachCount(),
                    "minimum_turn" to finalMatches.minOf { it.second },
                    "maximum_turn" to finalMatches.maxOf { it.second },
                    "status_counts" to samples.groupingBy { it.status }.eachCount(),
                    "failures" to failures.groupingBy { it }.eachCount(),
                    "schedule_lag" to distribution(lag.toList()),
                )
            val output = Path.of(System.getenv("PVP_LOAD_RESULT") ?: "/tmp/pvp-load-result.json")
            Files.writeString(output, mapper.writerWithDefaultPrettyPrinter().writeValueAsString(result))
            println("PVP_LOAD_RESULT=$output")
            clients.forEach { it.shutdownNow() }
            check(finalMatches.all { it.first == "ACTIVE" && it.second >= 2 }) { "Battles did not progress; inspect $output" }
            check(samples.count { it.kind == "poll" } == userCount * durationSeconds / 2) { "Polling target missed; inspect $output" }
            check(sloPassed) { "Latency/error SLO missed; inspect $output" }
            check(failures.isEmpty()) { "Load run has errors; inspect $output" }
        }

        companion object {
            @Container @JvmStatic
            val postgres = PostgreSQLContainer("postgres:18-alpine")

            @DynamicPropertySource @JvmStatic
            fun database(registry: DynamicPropertyRegistry) {
                registry.add("spring.datasource.hikari.leak-detection-threshold") { System.getenv("PVP_LEAK_THRESHOLD") ?: "0" }
                registry.add("spring.datasource.url", postgres::getJdbcUrl)
                registry.add("spring.datasource.username", postgres::getUsername)
                registry.add("spring.datasource.password", postgres::getPassword)
            }
        }
    }
