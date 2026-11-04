package com.pokeailday.catalog.infrastructure.persistence.query

import org.jooq.DSLContext
import org.jooq.JSONB
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.transaction.annotation.Transactional
import org.testcontainers.containers.PostgreSQLContainer
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest
@ActiveProfiles("test")
@Transactional
class CatalogDocumentRepositoryIntegrationTest
    @Autowired
    constructor(
        private val documents: CatalogDocumentRepository,
        private val dsl: DSLContext,
    ) {
        @Test
        fun `publication pointers are re-read after updates`() {
            val pointer = "test-catalog-pointer"
            dsl
                .insertInto(CatalogTables.metadata)
                .columns(CatalogTables.metadataKey, CatalogTables.metadataValue)
                .values(pointer, JSONB.valueOf("{\"version\":\"first\"}"))
                .execute()
            assertEquals("first", documents.activeVersion(pointer))
            dsl
                .update(CatalogTables.metadata)
                .set(CatalogTables.metadataValue, JSONB.valueOf("{\"version\":\"second\"}"))
                .where(CatalogTables.metadataKey.eq(pointer))
                .execute()
            assertEquals("second", documents.activeVersion(pointer))
            assertNull(documents.activeVersion("missing-pointer"))
        }

        @Test
        fun `definitions enforce category filters and preserve JSON`() {
            val version = "test-catalog-definition"
            val definition = JSONB.valueOf("{\"marker\":7}")
            dsl
                .insertInto(CatalogTables.rulesets)
                .columns(CatalogTables.version, CatalogTables.category, CatalogTables.definition)
                .values(version, "test-category", definition)
                .execute()
            assertEquals(definition, JSONB.valueOf(documents.definition(version, "test-category")))
            assertEquals(definition, JSONB.valueOf(documents.definition(version)))
            assertNull(documents.definition(version, "other-category"))
            assertNull(documents.definition("missing-version"))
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
