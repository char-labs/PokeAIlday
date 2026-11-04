package com.pokeailday.platform

import org.flywaydb.core.Flyway
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertDoesNotThrow
import org.testcontainers.containers.PostgreSQLContainer

class FlywayMigrationTests {
    @Test
    fun `version one creates service metadata table`() {
        PostgreSQLContainer("postgres:18-alpine").use { postgres ->
            postgres.start()
            val flyway =
                Flyway
                    .configure()
                    .dataSource(postgres.jdbcUrl, postgres.username, postgres.password)
                    .locations("classpath:migrations")
                    .load()

            flyway.migrate()

            postgres.createConnection("").use { connection ->
                assertDoesNotThrow {
                    connection.createStatement().use { statement ->
                        val query = "select value from service_metadata where metadata_key = 'active-wild-ruleset'"
                        statement.executeQuery(query).use { result ->
                            check(result.next())
                        }
                    }
                }
            }
        }
    }
}
