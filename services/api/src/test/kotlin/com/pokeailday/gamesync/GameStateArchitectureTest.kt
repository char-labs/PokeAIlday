package com.pokeailday.gamesync

import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.nio.file.Files
import java.nio.file.Path

class GameStateArchitectureTest {
    @Test fun `HTTP contracts domain and rules do not use dynamic Jackson trees`() {
        val root = Path.of("src/main/kotlin/com/pokeailday/gamesync")
        val forbidden = Regex("\\b(?:JsonNode|ObjectNode|ObjectMapper)\\b|\\.path\\s*\\(")
        val violations =
            Files.walk(root).use { files ->
                files
                    .filter { it.toString().endsWith(".kt") && "infrastructure" !in it.map { part -> part.toString() } }
                    .filter { forbidden.containsMatchIn(Files.readString(it)) }
                    .toList()
            }
        assertTrue(violations.isEmpty(), violations.joinToString("\n"))
    }
}
