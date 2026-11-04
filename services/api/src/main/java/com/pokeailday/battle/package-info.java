@org.springframework.modulith.ApplicationModule(
    type = org.springframework.modulith.ApplicationModule.Type.CLOSED,
    allowedDependencies = { "roster", "catalog :: api", "platform :: persistence" }
)
package com.pokeailday.battle;
