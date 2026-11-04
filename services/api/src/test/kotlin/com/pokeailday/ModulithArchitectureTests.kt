package com.pokeailday

import com.tngtech.archunit.base.DescribedPredicate
import com.tngtech.archunit.core.domain.JavaClass
import org.junit.jupiter.api.Test
import org.springframework.modulith.core.ApplicationModules

class ModulithArchitectureTests {
    @Test
    fun `application modules respect their declared boundaries`() {
        // Integration tests intentionally span modules; verify production dependency boundaries.
        val testTypes =
            DescribedPredicate.describe<JavaClass>("test classes and their nested types") {
                it.name.substringBefore('$').endsWith("Test") || it.name.substringBefore('$').endsWith("Tests")
            }
        ApplicationModules.of(PokeAIldayApplication::class.java, testTypes).verify()
    }
}
