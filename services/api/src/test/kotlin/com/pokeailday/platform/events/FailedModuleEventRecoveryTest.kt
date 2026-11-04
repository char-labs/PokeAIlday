package com.pokeailday.platform.events

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.mockito.ArgumentCaptor
import org.mockito.Mockito.mock
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`
import org.springframework.modulith.events.EventPublication
import org.springframework.modulith.events.FailedEventPublications
import org.springframework.modulith.events.ResubmissionOptions
import java.time.Duration
import java.time.Instant

class FailedModuleEventRecoveryTest {
    @Test
    fun `recovery bounds retries and waits before retrying a failed resubmission`() {
        val publications = mock(FailedEventPublications::class.java)
        val properties = EventRecoveryProperties()
        FailedModuleEventRecovery(publications, properties).resubmitFailedPublications()
        val captured = ArgumentCaptor.forClass(ResubmissionOptions::class.java)
        verify(publications).resubmit(captured.capture())
        val options = captured.value
        assertEquals(20, options.batchSize)
        assertEquals(20, options.maxInFlight)
        assertEquals(Duration.ofSeconds(30), options.minAge)

        val exhausted = publication(5, Instant.now().minusSeconds(120))
        val recentlyRetried = publication(2, Instant.now())
        val eligible = publication(2, Instant.now().minusSeconds(120))
        val firstFailure = publication(1, null)
        assertFalse(options.filter.test(exhausted))
        assertFalse(options.filter.test(recentlyRetried))
        assertTrue(options.filter.test(eligible))
        assertTrue(options.filter.test(firstFailure))
    }

    private fun publication(
        attempts: Int,
        lastResubmission: Instant?,
    ): EventPublication =
        mock(EventPublication::class.java).also {
            `when`(it.completionAttempts).thenReturn(attempts)
            `when`(it.lastResubmissionDate).thenReturn(lastResubmission)
        }
}
