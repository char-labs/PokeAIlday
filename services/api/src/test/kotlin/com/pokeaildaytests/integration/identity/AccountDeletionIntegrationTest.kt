package com.pokeaildaytests.integration.identity

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.application.AccountDeletionService
import org.jooq.DSLContext
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.transaction.annotation.Transactional
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.util.UUID

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(classes = [PokeAIldayApplication::class])
@ActiveProfiles("test")
@Transactional
class AccountDeletionIntegrationTest
    @Autowired
    constructor(
        private val dsl: DSLContext,
        private val service: AccountDeletionService,
    ) {
        @Test
        fun `deletion removes owned records and preserves another account`() {
            val owner = UUID.randomUUID()
            val other = UUID.randomUUID()
            val session = UUID.randomUUID()
            val device = UUID.randomUUID()
            val battle = UUID.randomUUID()
            for ((index, user) in listOf(owner, other).withIndex()) {
                dsl.execute(
                    "INSERT INTO app_users(id, provider_subject, nickname) VALUES (?, ?, ?)",
                    user,
                    (900000L + index).toString(),
                    "test-$index",
                )
                dsl.execute("INSERT INTO game_saves(user_id, version, schema_version, state) VALUES (?, 1, 1, '{}'::jsonb)", user)
            }
            dsl.execute(
                "INSERT INTO device_sessions(id,user_id,device_id,device_name,token_hash,expires_at) VALUES (?,?,?,'test',?,CURRENT_TIMESTAMP + INTERVAL '1 day')",
                session,
                owner,
                device,
                "a".repeat(64),
            )
            dsl.execute(
                "INSERT INTO login_codes(code_hash,user_id,device_id,device_name,expires_at) VALUES (?,?,?,'test',CURRENT_TIMESTAMP + INTERVAL '1 day')",
                "b".repeat(64),
                owner,
                device,
            )
            dsl.execute(
                "INSERT INTO realtime_save_versions(owner_id,save_version,updated_at,event_id) VALUES (?,1,CURRENT_TIMESTAMP,?)",
                owner,
                UUID.randomUUID(),
            )
            dsl.execute(
                "INSERT INTO battles(id,owner_id,ruleset_version,rng_algorithm_version,seed_commit,status,state_version,player_hit_points,opponent_hit_points) VALUES (?,?,'test','test',?,'WON',1,1,0)",
                battle,
                owner,
                "c".repeat(64),
            )
            dsl.execute("INSERT INTO battle_events(battle_id,sequence,event_type,payload) VALUES (?,1,'test','{}'::jsonb)", battle)
            dsl.execute(
                "INSERT INTO battle_command_receipts(battle_id,command_id,command_type,resulting_state_version,result) VALUES (?,?,'test',1,'{}'::jsonb)",
                battle,
                UUID.randomUUID(),
            )
            dsl.execute(
                "INSERT INTO game_command_receipts(id,owner_id,command_id,request,response) VALUES (?,?,?,'test','{}'::jsonb)",
                UUID.randomUUID(),
                owner,
                UUID.randomUUID(),
            )
            dsl.execute(
                "INSERT INTO event_publication(id,publication_date,listener_id,serialized_event,event_type) VALUES (?,CURRENT_TIMESTAMP,'test',?,'test')",
                UUID.randomUUID(),
                "{\"ownerId\":\"$owner\"}",
            )
            service.delete(AuthenticatedDevice(owner, session, device))
            for ((table, column) in listOf(
                "app_users" to "id",
                "game_saves" to "user_id",
                "device_sessions" to "user_id",
                "login_codes" to "user_id",
                "realtime_save_versions" to "owner_id",
                "game_command_receipts" to "owner_id",
                "battles" to "owner_id",
            )) {
                assertEquals(0, dsl.fetchOne("SELECT count(*) FROM $table WHERE $column = ?", owner)!!.get(0, Int::class.java))
            }
            for (table in listOf("battle_events", "battle_command_receipts")) {
                assertEquals(0, dsl.fetchOne("SELECT count(*) FROM $table WHERE battle_id = ?", battle)!!.get(0, Int::class.java))
            }
            assertEquals(
                0,
                dsl
                    .fetchOne(
                        "SELECT count(*) FROM event_publication WHERE serialized_event::jsonb ->> 'ownerId' = ?",
                        owner.toString(),
                    )!!
                    .get(0, Int::class.java),
            )
            assertEquals(1, dsl.fetchOne("SELECT count(*) FROM app_users WHERE id = ?", other)!!.get(0, Int::class.java))
            assertEquals(1, dsl.fetchOne("SELECT count(*) FROM game_saves WHERE user_id = ?", other)!!.get(0, Int::class.java))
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
