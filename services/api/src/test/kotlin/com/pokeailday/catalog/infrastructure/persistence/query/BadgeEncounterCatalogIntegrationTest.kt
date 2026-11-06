package com.pokeailday.catalog.infrastructure.persistence.query

import com.pokeailday.catalog.api.WildCatalog
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest
@ActiveProfiles("test")
class BadgeEncounterCatalogIntegrationTest
    @Autowired
    constructor(
        private val catalogs: WildCatalog,
    ) {
        @Test
        fun `migration activates badge policy while preserving all prior catalog rules`() {
            val previous = catalogs.get("hgss-wild-v4")
            val current = catalogs.get("hgss-wild-v5")
            assertEquals("hgss-wild-v5", current.version)
            assertNull(previous.rules.badgeEncounterPolicy)
            assertNotNull(current.rules.badgeEncounterPolicy)
            assertEquals(previous.rules, current.rules.copy(badgeEncounterPolicy = null))
            val policy = requireNotNull(current.rules.badgeEncounterPolicy)
            assertEquals("badge-encounters-v1", policy.version)
            assertEquals(151, policy.species.size)
            assertEquals(40, policy.legendaryGuarantee)
        }

        companion object {
            @Container
            @JvmStatic
            val postgres = PostgreSQLContainer("postgres:18-alpine")

            @DynamicPropertySource
            @JvmStatic
            fun database(registry: DynamicPropertyRegistry) {
                registry.add("spring.datasource.url", postgres::getJdbcUrl)
                registry.add("spring.datasource.username", postgres::getUsername)
                registry.add("spring.datasource.password", postgres::getPassword)
            }
        }
    }
