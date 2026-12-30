package com.pokeaildaytests.integration.matchmaking

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.gamesync.application.PvpBattleService
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.DeviceSessionFilter
import com.pokeailday.identity.application.AccountDeletionService
import com.pokeailday.matchmaking.api.controller.BattleInvitationController
import com.pokeailday.matchmaking.application.BattleInvitationService
import com.pokeailday.matchmaking.domain.BattleInvitationRepository
import com.pokeailday.matchmaking.domain.InvitationStatus
import org.jooq.DSLContext
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.http.MediaType
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.context.bean.override.mockito.MockitoBean
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post
import org.springframework.test.web.servlet.setup.MockMvcBuilders
import org.springframework.test.web.servlet.setup.StandaloneMockMvcBuilder
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.server.ResponseStatusException
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.time.Instant
import java.util.UUID
import java.util.concurrent.Callable
import java.util.concurrent.Executors

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(classes = [PokeAIldayApplication::class])
@ActiveProfiles("test")
class BattleInvitationIntegrationTest
    @Autowired
    constructor(
        private val service: BattleInvitationService,
        private val repository: BattleInvitationRepository,
        private val dsl: DSLContext,
        private val transactions: TransactionTemplate,
        private val deletion: AccountDeletionService,
        private val controller: BattleInvitationController,
        private val authentication: DeviceSessionFilter,
    ) {
        @MockitoBean lateinit var battles: PvpBattleService

        private fun user(): UUID {
            val value = UUID.randomUUID()
            dsl
                .insertInto(table("app_users"))
                .columns(
                    field("id", SQLDataType.UUID),
                    field("provider_subject", SQLDataType.VARCHAR),
                    field("nickname", SQLDataType.VARCHAR),
                ).values(value, value.mostSignificantBits.toString(), "trainer-${value.toString().take(8)}")
                .execute()
            return value
        }

        @Test fun `invites persist idempotently enforce ownership expire and delete with account`() {
            val sender = user()
            val recipient = user()
            val outsider = user()
            val id = UUID.randomUUID()
            val first = service.send(sender, recipient, id)
            assertEquals(id, first.id)
            assertEquals(first.id, service.send(sender, recipient, id).id)
            assertEquals(1, service.inbox(recipient).invitations.size)
            assertEquals(
                409,
                assertThrows(ResponseStatusException::class.java) {
                    service.send(sender, recipient, UUID.randomUUID())
                }.statusCode.value(),
            )
            assertEquals(
                403,
                assertThrows(ResponseStatusException::class.java) {
                    service.respond(sender, id, InvitationStatus.ACCEPTED)
                }.statusCode.value(),
            )
            assertEquals(
                404,
                assertThrows(ResponseStatusException::class.java) {
                    service.respond(outsider, id, InvitationStatus.ACCEPTED)
                }.statusCode.value(),
            )
            assertEquals(InvitationStatus.ACCEPTED, service.respond(recipient, id, InvitationStatus.ACCEPTED).status)
            assertEquals(InvitationStatus.ACCEPTED, service.respond(recipient, id, InvitationStatus.ACCEPTED).status)
            assertEquals(
                409,
                assertThrows(ResponseStatusException::class.java) {
                    service.respond(sender, id, InvitationStatus.CANCELLED)
                }.statusCode.value(),
            )
            val second = service.send(sender, recipient, UUID.randomUUID())
            dsl
                .update(table("battle_invitations"))
                .set(field("expires_at", SQLDataType.INSTANT), Instant.now().minusSeconds(1))
                .where(field("id", SQLDataType.UUID).eq(second.id))
                .execute()
            assertEquals(
                InvitationStatus.EXPIRED,
                service
                    .inbox(recipient)
                    .invitations
                    .first { it.id == second.id }
                    .status,
            )
            assertEquals(
                409,
                assertThrows(ResponseStatusException::class.java) {
                    service.respond(recipient, second.id, InvitationStatus.ACCEPTED)
                }.statusCode.value(),
            )
            deletion.delete(AuthenticatedDevice(recipient, UUID.randomUUID(), UUID.randomUUID()))
            assertNull(repository.find(id))
            assertNull(repository.find(second.id))
        }

        @Test fun `rollback and simultaneous duplicate invitations do not leak records`() {
            val sender = user()
            val recipient = user()
            val rolledBack = UUID.randomUUID()
            assertThrows(IllegalStateException::class.java) {
                transactions.executeWithoutResult {
                    service.send(sender, recipient, rolledBack)
                    error("rollback")
                }
            }
            assertNull(repository.find(rolledBack))
            Executors.newVirtualThreadPerTaskExecutor().use { executor ->
                val attempts =
                    executor
                        .invokeAll(
                            List(2) {
                                Callable {
                                    try {
                                        service.send(sender, recipient, UUID.randomUUID())
                                        200
                                    } catch (
                                        error: ResponseStatusException,
                                    ) {
                                        error.statusCode.value()
                                    }
                                }
                            },
                        ).map { it.get() }
                assertEquals(listOf(200, 409), attempts.sorted())
            }
            assertEquals(1, service.inbox(recipient).invitations.size)
            assertNotNull(
                service
                    .inbox(sender)
                    .invitations
                    .first()
                    .senderName,
            )
        }

        @Test fun `self and unknown accounts rejected and persistent sender limit survives requests`() {
            val sender = user()
            assertEquals(
                400,
                assertThrows(ResponseStatusException::class.java) { service.send(sender, sender, UUID.randomUUID()) }.statusCode.value(),
            )
            assertEquals(
                404,
                assertThrows(ResponseStatusException::class.java) {
                    service.send(sender, UUID.randomUUID(), UUID.randomUUID())
                }.statusCode.value(),
            )
            repeat(10) { service.send(sender, user(), UUID.randomUUID()) }
            assertEquals(
                429,
                assertThrows(ResponseStatusException::class.java) { service.send(sender, user(), UUID.randomUUID()) }.statusCode.value(),
            )
        }

        @Test fun `HTTP inbox requires authentication and participants cannot respond for strangers`() {
            val secured = MockMvcBuilders.standaloneSetup(controller).addFilters<StandaloneMockMvcBuilder>(authentication).build()
            assertEquals(
                401,
                secured
                    .perform(get("/v1/battle-invitations"))
                    .andReturn()
                    .response.status,
            )
            val sender = user()
            val recipient = user()
            val stranger = user()
            val invitation = service.send(sender, recipient, UUID.randomUUID())
            val mvc = MockMvcBuilders.standaloneSetup(controller).build()
            val principal = AuthenticatedDevice(recipient, UUID.randomUUID(), UUID.randomUUID())
            assertEquals(
                200,
                mvc
                    .perform(
                        get("/v1/battle-invitations").requestAttr(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE, principal),
                    ).andReturn()
                    .response.status,
            )
            val outsider = AuthenticatedDevice(stranger, UUID.randomUUID(), UUID.randomUUID())
            assertEquals(
                404,
                mvc
                    .perform(
                        post("/v1/battle-invitations/${invitation.id}/response")
                            .requestAttr(DeviceSessionFilter.PRINCIPAL_ATTRIBUTE, outsider)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("""{"status":"ACCEPTED"}"""),
                    ).andReturn()
                    .response.status,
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
    }
