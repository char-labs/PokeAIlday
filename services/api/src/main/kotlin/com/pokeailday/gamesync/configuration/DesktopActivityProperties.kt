package com.pokeailday.gamesync.configuration
import org.springframework.boot.context.properties.ConfigurationProperties

@ConfigurationProperties("pokeailday.desktop-activity")
data class DesktopActivityProperties(
    val secondsPerXp: Int = 60,
    val dailyXpLimit: Int = 60,
    val cliCooldownSeconds: Int = 120,
) {
    init {
        require(secondsPerXp in 1..3600 && dailyXpLimit in 0..1000 && cliCooldownSeconds in 30..3600)
    }
}
