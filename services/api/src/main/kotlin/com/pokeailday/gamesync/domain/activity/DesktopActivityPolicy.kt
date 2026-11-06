package com.pokeailday.gamesync.domain.activity
import java.time.Duration
import java.time.Instant
import java.time.ZoneOffset
import java.util.UUID

object DesktopActivityPolicy {
    fun observe(
        previous: DesktopActivityState?,
        now: Instant,
        device: UUID,
        activeSeconds: Int,
        secondsPerXp: Int,
        dailyLimit: Int,
        cliCooldown: Int,
    ): DesktopActivityDecision {
        val day = now.atOffset(ZoneOffset.UTC).toLocalDate()
        val old = previous ?: DesktopActivityState(day)
        val sameDay = old.day == day
        val xp = if (sameDay) old.xp else 0
        val elapsed = old.lastAt?.let { Duration.between(it, now).seconds } ?: 0
        val cooling = old.lastCliAt?.let { Duration.between(it, now).seconds < cliCooldown } ?: false
        val continuous = sameDay && old.device == device && elapsed in 1..45 && activeSeconds > 0 && !cooling
        val acceptedSeconds = if (continuous) minOf(activeSeconds.toLong(), elapsed, 30L).toInt() else 0
        val seconds = if (continuous) old.seconds + acceptedSeconds else 0
        val award = minOf(seconds / secondsPerXp, maxOf(0, dailyLimit - xp))
        val remainder = if (xp + award >= dailyLimit) 0 else seconds % secondsPerXp
        return DesktopActivityDecision(
            DesktopActivityState(
                day,
                xp + award,
                remainder,
                if (activeSeconds > 0 && !cooling) now else null,
                device,
                old.lastCliAt,
            ),
            award,
            acceptedSeconds,
        )
    }
}
