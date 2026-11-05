package com.pokeailday.distribution.application

import org.springframework.boot.context.properties.ConfigurationProperties

@ConfigurationProperties("pokeailday.distribution")
data class DistributionProperties(
    val allowedArtifactHosts: Set<String> = emptySet(),
)
