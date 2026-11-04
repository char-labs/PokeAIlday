@org.springframework.modulith.ApplicationModule(
    type = org.springframework.modulith.ApplicationModule.Type.CLOSED,
    allowedDependencies = {"identity", "catalog :: api", "battle :: api", "platform :: persistence"}
)
package com.pokeailday.gamesync;
