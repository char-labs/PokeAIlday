package com.pokeailday

import org.springframework.boot.autoconfigure.SpringBootApplication
import org.springframework.boot.runApplication
import org.springframework.modulith.Modulithic

@SpringBootApplication
@Modulithic(systemName = "PokeAIlday")
class PokeAIldayApplication

fun main(args: Array<String>) {
    runApplication<PokeAIldayApplication>(*args)
}
