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
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.transaction.support.TransactionTemplate
import tools.jackson.databind.ObjectMapper
import java.nio.file.Files
import java.nio.file.Path
import java.time.Instant
import java.util.UUID

@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(classes = [PokeAIldayApplication::class], webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ActiveProfiles("test")
@EnabledIfEnvironmentVariable(named = "PVP_LOAD_SEED", matches = "true")
class PvpLoadFixtureTest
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
        fun `seed only a fresh isolated local load database`() {
            check(dsl.fetchOne("SELECT count(*) FROM app_users")!!.get(0, Int::class.java) == 0)
            val count = System.getenv("PVP_LOAD_USERS").toInt()
            require(count in 2..1000 && count % 2 == 0)
            val players = mutableListOf<Map<String, String>>()
            repeat(count / 2) {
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
                    players.add(mapOf("battle" to battle.toString(), "token" to token))
                }
            }
            // Exclude the separate API's startup time. Normal 60-second deadlines resume on the first resolved turn.
            dsl.execute(
                "UPDATE pvp_matches SET state = jsonb_set(state, '{deadline}', ?::jsonb), next_check_at = now()+interval '10 minutes'",
                mapper.writeValueAsString(Instant.now().plusSeconds(600)),
            )
            Files.writeString(Path.of(System.getenv("PVP_LOAD_FIXTURE")), mapper.writeValueAsString(players))
        }

        companion object {
            @DynamicPropertySource @JvmStatic
            fun database(registry: DynamicPropertyRegistry) {
                val url = System.getenv("PVP_LOAD_JDBC_URL") ?: error("An isolated load-test database is required")
                require(Regex("jdbc:postgresql://127\\.0\\.0\\.1:[0-9]+/pvp_load_test").matches(url))
                registry.add("spring.datasource.url") { url }
                registry.add("spring.datasource.username") { "pvp_load_test" }
                registry.add("spring.datasource.password") { System.getenv("PVP_LOAD_DB_PASSWORD") }
            }
        }
    }
