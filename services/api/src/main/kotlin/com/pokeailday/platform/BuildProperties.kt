package com.pokeailday.platform

import org.springframework.boot.context.properties.ConfigurationProperties

@ConfigurationProperties("info.build")
data class BuildProperties(
    val version: String = "0.1.0-SNAPSHOT",
    val revision: String = "dev",
)
