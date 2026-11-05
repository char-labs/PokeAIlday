package com.pokeailday.matchmaking

import org.springframework.modulith.ApplicationModule
import org.springframework.modulith.PackageInfo

@PackageInfo
@ApplicationModule(
    type = ApplicationModule.Type.CLOSED,
    allowedDependencies = ["battle :: api", "identity", "platform :: persistence", "gamesync"],
)
internal object MatchmakingModule
