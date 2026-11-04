package com.pokeailday.battle

import org.flywaydb.core.Flyway
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.testcontainers.containers.PostgreSQLContainer
import java.sql.SQLException

class BattleSchemaMigrationTests {
    @Test
    fun `battle foundation tables are created and event sequence is unique per battle`() {
        PostgreSQLContainer("postgres:18-alpine").use { postgres ->
            postgres.start()
            Flyway
                .configure()
                .dataSource(postgres.jdbcUrl, postgres.username, postgres.password)
                .locations("classpath:migrations")
                .load()
                .migrate()

            postgres.createConnection("").use { connection ->
                connection.createStatement().use { statement ->
                    val tables =
                        statement
                            .executeQuery(
                                """
                                select table_name
                                from information_schema.tables
                                where table_schema = 'public'
                                """.trimIndent(),
                            ).use { result ->
                                buildSet {
                                    while (result.next()) add(result.getString("table_name"))
                                }
                            }
                    assertEquals(
                        setOf("rulesets", "battles", "battle_events", "battle_command_receipts"),
                        tables.intersect(setOf("rulesets", "battles", "battle_events", "battle_command_receipts")),
                    )

                    statement.executeUpdate(
                        """
                        insert into rulesets (version, category, definition)
                        values ('schema-test-v1', 'battle', '{}'::jsonb)
                        """.trimIndent(),
                    )
                    statement.executeUpdate(
                        """
                        insert into battles (
                          id, owner_id, ruleset_version, rng_algorithm_version, seed_commit,
                          status, state_version, player_hit_points, opponent_hit_points
                        ) values (
                          '00000000-0000-0000-0000-000000000001',
                          '00000000-0000-0000-0000-000000000002',
                          'schema-test-v1', 'hmac-sha256-v1', repeat('0', 64), 'ACTIVE', 0, 10, 10
                        )
                        """.trimIndent(),
                    )
                    statement.executeUpdate(
                        """
                        insert into battle_events (battle_id, sequence, event_type, payload)
                        values ('00000000-0000-0000-0000-000000000001', 1, 'BattleCreated', '{}'::jsonb)
                        """.trimIndent(),
                    )

                    assertThrows<SQLException> {
                        statement.executeUpdate(
                            """
                            insert into battle_events (battle_id, sequence, event_type, payload)
                            values ('00000000-0000-0000-0000-000000000001', 1, 'TurnStarted', '{}'::jsonb)
                            """.trimIndent(),
                        )
                    }
                }
            }
        }
    }
}
