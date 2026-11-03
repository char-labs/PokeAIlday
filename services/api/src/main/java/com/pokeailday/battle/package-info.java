@org.springframework.modulith.ApplicationModule(
    type = org.springframework.modulith.ApplicationModule.Type.CLOSED,
    allowedDependencies = { "roster", "catalog :: api" }
)
package com.pokeailday.battle;
