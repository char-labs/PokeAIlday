@org.springframework.modulith.ApplicationModule(
    type = org.springframework.modulith.ApplicationModule.Type.CLOSED,
    allowedDependencies = {"battle :: api", "gamesync :: events"}
)
package com.pokeailday.realtime;
