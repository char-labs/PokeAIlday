package com.pokeailday

import org.junit.jupiter.api.Test
import org.springframework.modulith.core.ApplicationModules

class ModulithArchitectureTests {
    @Test
    fun `application modules respect their declared boundaries`() {
        ApplicationModules.of(PokeAIldayApplication::class.java).verify()
    }
}
