package com.pokeailday.battle

import org.springframework.modulith.ApplicationModule
import org.springframework.modulith.PackageInfo

@PackageInfo
@ApplicationModule(
    type = ApplicationModule.Type.CLOSED,
    allowedDependencies = ["roster", "catalog :: api", "platform :: persistence"],
)
internal object BattleModule
