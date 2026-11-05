package com.pokeailday.distribution

import com.pokeailday.distribution.application.AppUpdateService
import com.pokeailday.distribution.application.DistributionProperties
import com.pokeailday.distribution.application.ReleasePublishingService
import com.pokeailday.distribution.domain.AppDistributionRepository
import com.pokeailday.distribution.domain.AppRelease
import com.pokeailday.distribution.domain.AppUpdatePolicy
import com.pokeailday.distribution.domain.SystemVersion
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import java.time.Instant
import java.util.Base64
import java.util.UUID

class AppUpdateServiceTest {
    private val repository = mock(AppDistributionRepository::class.java)
    private val service = AppUpdateService(repository)

    private fun release(
        build: Long = 20,
        os: String = "14.0.0",
        arch: String = "universal",
    ) = AppRelease(
        UUID.randomUUID(),
        "macos",
        arch,
        "stable",
        "0.$build.0",
        build,
        os,
        "https://updates.example.test/app.zip",
        100,
        "a".repeat(64),
        Base64.getEncoder().encodeToString(ByteArray(64)),
        "Changes",
        Instant.now().minusSeconds(10),
    )

    @Test fun `numeric builds and OS versions choose the newest compatible release`() {
        `when`(
            repository.releases("macos", "stable"),
        ).thenReturn(listOf(release(9), release(20), release(30, "16.0.0"), release(40, arch = "x86_64")))
        `when`(repository.policy("macos", "stable")).thenReturn(AppUpdatePolicy(UUID.randomUUID(), "macos", "stable", 10, true))
        assertEquals("required", service.check("macos", "14.10.0", "arm64", 9, "stable").decision)
        assertEquals("optional", service.check("macos", "14.10.0", "arm64", 10, "stable").decision)
        assertEquals(20, service.check("macos", "14.10.0", "arm64", 10, "stable").targetRelease!!.buildNumber)
        assertEquals("upToDate", service.check("macos", "14.10.0", "arm64", 20, "stable").decision)
        assertEquals("osUnsupported", service.check("macos", "13.0.0", "arm64", 9, "stable").decision)
        assertTrue(SystemVersion.parse("14.10") > SystemVersion.parse("14.9.9"))
    }

    @Test fun `disabled enforcement and unpublished releases never create a required update`() {
        `when`(repository.policy("macos", "stable")).thenReturn(AppUpdatePolicy(UUID.randomUUID(), "macos", "stable", 10, false))
        `when`(
            repository.releases("macos", "stable"),
        ).thenReturn(listOf(release().copy(status = "revoked"), release(30).copy(publishedAt = Instant.now().plusSeconds(600))))
        assertEquals("upToDate", service.check("macos", "14.0", "arm64", 1, "stable").decision)
        assertEquals(0, service.enforcedMinimum())
    }

    @Test fun `publishing refuses untrusted URLs and impossible minimums`() {
        val publishing = ReleasePublishingService(repository, DistributionProperties(setOf("updates.example.test")))
        assertThrows(IllegalArgumentException::class.java) { publishing.publish(release().copy(artifactURL = "https://evil.test/app.zip")) }
        assertThrows(IllegalArgumentException::class.java) { publishing.publish(release().copy(edSignature = "bad")) }
        `when`(repository.releases("macos", "stable")).thenReturn(emptyList())
        assertThrows(
            IllegalArgumentException::class.java,
        ) { publishing.policy(AppUpdatePolicy(UUID.randomUUID(), "macos", "stable", 10, true)) }
        assertThrows(IllegalArgumentException::class.java) { SystemVersion.parse("14.beta") }
    }
}
