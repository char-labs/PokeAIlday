package com.pokeaildaytests.integration.platform

import com.pokeailday.PokeAIldayApplication
import com.zaxxer.hikari.HikariDataSource
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.test.web.server.LocalServerPort
import org.springframework.context.annotation.Import
import org.springframework.test.annotation.DirtiesContext
import org.springframework.test.context.ActiveProfiles
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.time.Duration

@Testcontainers
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_CLASS)
@SpringBootTest(
    classes = [PokeAIldayApplication::class],
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = [
        "spring.datasource.hikari.maximum-pool-size=2",
        "spring.datasource.hikari.connection-timeout=1000",
        "spring.datasource.hikari.minimum-idle=0",
    ],
)
@Import(ConnectionProbeController::class)
@ActiveProfiles("test")
class JpaConnectionReleaseIntegrationTest
    @Autowired
    constructor(
        private val dataSource: HikariDataSource,
    ) {
        @LocalServerPort private var port: Int = 0

        @Test
        fun `completed JPA transaction releases connection before subsequent jOOQ read`() {
            dataSource.maximumPoolSize = 1
            dataSource.hikariPoolMXBean.softEvictConnections()
            HttpClient.newHttpClient().use { client ->
                val request =
                    HttpRequest
                        .newBuilder(URI("http://127.0.0.1:$port/connection-probe"))
                        .timeout(Duration.ofSeconds(5))
                        .build()
                repeat(3) {
                    val response = client.send(request, HttpResponse.BodyHandlers.ofString())
                    assertEquals(200, response.statusCode(), response.body())
                    assertEquals("1", response.body())
                }
            }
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
