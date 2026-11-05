package com.pokeaildaytests.integration.distribution

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.distribution.api.controller.AppUpdateController
import com.pokeailday.distribution.application.AppUpdateService
import com.pokeailday.distribution.application.ReleasePublishingService
import com.pokeailday.distribution.domain.AppRelease
import com.pokeailday.distribution.domain.AppUpdatePolicy
import com.pokeailday.distribution.infrastructure.persistence.DistributionTables
import com.pokeailday.distribution.infrastructure.web.AppUpdateGateFilter
import org.jooq.DSLContext
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post
import org.springframework.test.web.servlet.setup.MockMvcBuilders
import org.springframework.test.web.servlet.setup.StandaloneMockMvcBuilder
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.time.Instant
import java.util.Base64
import java.util.UUID

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(
    classes = [PokeAIldayApplication::class],
    properties = ["pokeailday.distribution.allowed-artifact-hosts[0]=updates.example.test"],
)
@ActiveProfiles("test")
class AppDistributionIntegrationTest
    @Autowired
    constructor(
        private val publishing: ReleasePublishingService,
        private val service: AppUpdateService,
        private val controller: AppUpdateController,
        private val gate: AppUpdateGateFilter,
        private val dsl: DSLContext,
    ) {
        @Test fun `committed releases policies and soft deletion drive public checks and 426 gating`() {
            val release =
                AppRelease(
                    UUID.randomUUID(),
                    "macos",
                    "universal",
                    "stable",
                    "0.2.0",
                    2,
                    "14.0.0",
                    "https://updates.example.test/app.zip",
                    100,
                    "a".repeat(64),
                    Base64.getEncoder().encodeToString(ByteArray(64)),
                    "Changes",
                    Instant.now().minusSeconds(1),
                )
            publishing.publish(release)
            assertEquals("optional", service.check("macos", "14.0.0", "arm64", 1, "stable").decision)
            val policyId = UUID.fromString("56c65e5f-7dc6-403b-a0d7-5866cc31c7b3")
            publishing.policy(AppUpdatePolicy(policyId, "macos", "stable", 2, true))
            assertEquals("required", service.check("macos", "14.0.0", "arm64", 1, "stable").decision)
            val mvc = MockMvcBuilders.standaloneSetup(controller).addFilters<StandaloneMockMvcBuilder>(gate).build()
            assertEquals(
                200,
                mvc
                    .perform(
                        get("/v1/app-updates/check")
                            .param("platform", "macos")
                            .param("osVersion", "14.0.0")
                            .param("architecture", "arm64")
                            .param("buildNumber", "1"),
                    ).andReturn()
                    .response.status,
            )
            assertEquals(
                426,
                mvc
                    .perform(post("/v1/game/commands"))
                    .andReturn()
                    .response.status,
            )
            assertEquals(
                404,
                mvc
                    .perform(
                        post("/v1/game/commands").header("X-PokeAIlday-Platform", "macos").header("X-PokeAIlday-Build", "2"),
                    ).andReturn()
                    .response.status,
            )
            assertEquals(
                404,
                mvc
                    .perform(get("/v1/auth/session/refresh"))
                    .andReturn()
                    .response.status,
            )
            val t = DistributionTables
            dsl
                .update(t.releases)
                .set(t.deleted, Instant.now())
                .where(t.id.eq(release.id))
                .execute()
            assertEquals("osUnsupported", service.check("macos", "14.0.0", "arm64", 1, "stable").decision)
        }

        companion object {
            @Container @JvmStatic
            val postgres = PostgreSQLContainer("postgres:18-alpine")

            @DynamicPropertySource @JvmStatic
            fun properties(registry: DynamicPropertyRegistry) {
                registry.add("spring.datasource.url", postgres::getJdbcUrl)
                registry.add("spring.datasource.username", postgres::getUsername)
                registry.add("spring.datasource.password", postgres::getPassword)
            }
        }
    }
