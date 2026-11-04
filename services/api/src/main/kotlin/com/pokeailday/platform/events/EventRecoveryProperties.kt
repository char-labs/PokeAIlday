package com.pokeailday.platform.events

import org.springframework.boot.context.properties.ConfigurationProperties
import java.time.Duration

@ConfigurationProperties("pokeailday.events.recovery")
data class EventRecoveryProperties(
    val interval: Duration = Duration.ofSeconds(60),
    val minimumAge: Duration = Duration.ofSeconds(30),
    val maximumAttempts: Int = 5,
    val batchSize: Int = 20,
    val maximumInFlight: Int = 20,
) {
    init {
        require(!interval.isNegative && !interval.isZero)
        require(!minimumAge.isNegative)
        require(maximumAttempts > 0 && batchSize > 0 && maximumInFlight > 0)
    }
}
