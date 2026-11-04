package com.pokeailday.platform.events

import org.springframework.modulith.events.FailedEventPublications
import org.springframework.modulith.events.ResubmissionOptions
import org.springframework.scheduling.annotation.Scheduled
import org.springframework.stereotype.Component
import java.time.Instant

@Component
class FailedModuleEventRecovery(
    private val publications: FailedEventPublications,
    private val properties: EventRecoveryProperties,
) {
    @Scheduled(
        initialDelayString = "\${pokeailday.events.recovery.interval:60s}",
        fixedDelayString = "\${pokeailday.events.recovery.interval:60s}",
    )
    fun resubmitFailedPublications() {
        val retryBefore = Instant.now().minus(properties.minimumAge)
        publications.resubmit(
            ResubmissionOptions
                .defaults()
                .withBatchSize(properties.batchSize)
                .withMaxInFlight(properties.maximumInFlight)
                .withMinAge(properties.minimumAge)
                .withFilter { publication ->
                    publication.completionAttempts < properties.maximumAttempts &&
                        (publication.lastResubmissionDate?.isBefore(retryBefore) != false)
                },
        )
    }
}
