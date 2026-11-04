package com.pokeailday.battle.infrastructure.persistence.command

import com.pokeailday.battle.api.BattleQueryService
import com.pokeailday.battle.domain.Battle
import com.pokeailday.battle.domain.BattleAction
import com.pokeailday.battle.domain.BattleRules
import com.pokeailday.battle.domain.BattleSeed
import com.pokeailday.catalog.api.BattleRuleset
import com.pokeailday.catalog.api.BattleRulesetCatalog
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.testcontainers.containers.PostgreSQLContainer
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import java.util.UUID

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest
@ActiveProfiles("test")
class BattlePersistenceAdapterIntegrationTest
    @Autowired
    constructor(
        private val adapter: BattlePersistenceAdapter,
        private val repository: BattleJpaRepository,
        private val rulesets: BattleRulesetCatalog,
        private val queries: BattleQueryService,
    ) {
        @Test
        fun `rulesets are read through the catalog projection`() {
            assertEquals(BattleRuleset("npc-v1", 10, 10, 2, 2), rulesets.get("npc-v1"))
        }

        @Test
        fun `new aggregate is saved and existing aggregate is applied through a managed entity`() {
            val battle =
                Battle.start(
                    id = UUID.randomUUID(),
                    ownerId = UUID.randomUUID(),
                    rules = BattleRules("npc-v1", 10, 10, 2, 2),
                    seed = BattleSeed.fromUtf8("integration-seed"),
                )

            adapter.save(battle)
            assertEquals(1, repository.count())
            assertEquals(0, repository.findById(battle.snapshot().id).orElseThrow().version)

            battle.submit(BattleAction.STRIKE, UUID.randomUUID(), expectedStateVersion = 0)
            adapter.save(battle)

            val saved = repository.findById(battle.snapshot().id).orElseThrow()
            assertEquals(1, saved.stateVersion)
            assertEquals(1, saved.version)
            val detail = queries.getBattle(battle.snapshot().ownerId, battle.snapshot().id)!!
            assertFalse(detail.events.isEmpty())
            assertEquals(battle.snapshot().id, detail.id)
            assertEquals(battle.snapshot().stateVersion, detail.stateVersion)
            assertEquals(detail.events.map { it.sequence }.sorted(), detail.events.map { it.sequence })
            assertNull(queries.getBattle(UUID.randomUUID(), battle.snapshot().id))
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
