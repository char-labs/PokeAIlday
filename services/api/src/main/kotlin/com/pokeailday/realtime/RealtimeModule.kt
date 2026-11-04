package com.pokeailday.realtime

import org.springframework.modulith.ApplicationModule
import org.springframework.modulith.PackageInfo

@PackageInfo
@ApplicationModule(
    type = ApplicationModule.Type.CLOSED,
    allowedDependencies = ["battle :: api", "gamesync :: events", "identity"],
)
internal object RealtimeModule
