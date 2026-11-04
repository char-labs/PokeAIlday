package com.pokeailday.gamesync

import org.springframework.modulith.ApplicationModule
import org.springframework.modulith.PackageInfo

@PackageInfo
@ApplicationModule(
    type = ApplicationModule.Type.CLOSED,
    allowedDependencies = ["identity", "catalog :: api", "battle :: api", "platform :: persistence"],
)
internal object GameSyncModule
