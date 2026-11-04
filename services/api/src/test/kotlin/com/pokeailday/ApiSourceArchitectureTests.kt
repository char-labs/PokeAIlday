package com.pokeailday

import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.nio.file.Files
import java.nio.file.Path

class ApiSourceArchitectureTests {
    private val sourceRoot = Path.of("src/main/kotlin")

    @Test
    fun `top level types have individually named files`() {
        val declaration = Regex("^(?:(?:data|sealed|enum|abstract|open|internal|public|value) )*(?:class|interface|object) (\\w+)")
        val violations =
            kotlinFiles().mapNotNull { path ->
                val names = Files.readAllLines(path).mapNotNull { declaration.find(it)?.groupValues?.get(1) }
                if (names.size > 1 || names.singleOrNull()?.let { "$it.kt" != path.fileName.toString() } == true) {
                    "$path: $names"
                } else {
                    null
                }
            }
        assertTrue(violations.isEmpty(), violations.joinToString("\n"))
    }

    @Test
    fun `controllers and HTTP models use role packages`() {
        val violations =
            kotlinFiles().filter { path ->
                val name = path.fileName.toString()
                val normalized = path.toString().replace('\\', '/')
                when {
                    name.endsWith("Controller.kt") -> "/api/controller/" !in normalized
                    name.endsWith("Request.kt") -> "/api/request/" !in normalized
                    name.endsWith("Response.kt") -> "/api/response/" !in normalized
                    else -> false
                }
            }
        assertTrue(violations.isEmpty(), violations.joinToString("\n"))
    }

    @Test
    fun `persistence uses jooq instead of JDBC templates`() {
        val violations =
            kotlinFiles().filter { path ->
                Regex("\\b(?:JdbcTemplate|NamedParameterJdbcTemplate)\\b").containsMatchIn(Files.readString(path))
            }
        assertTrue(violations.isEmpty(), violations.joinToString("\n"))
    }

    @Test
    fun `data adapters do not execute plain SQL strings`() {
        val plainSql = Regex("\\.(?:fetch|fetchOne|execute)\\s*\\(\\s*\"")
        val violations =
            kotlinFiles().filter { path ->
                "infrastructure" in path.map { it.toString() } && plainSql.containsMatchIn(Files.readString(path))
            }
        assertTrue(violations.isEmpty(), violations.joinToString("\n"))
    }

    @Test
    fun `production writes defer explicit flush to transaction commit`() {
        val explicitFlush = Regex("\\.(?:saveAndFlush|saveAllAndFlush|flush)\\s*\\(")
        val violations = kotlinFiles().filter { explicitFlush.containsMatchIn(Files.readString(it)) }
        assertTrue(violations.isEmpty(), violations.joinToString("\n"))
    }

    @Test
    fun `database access stays in infrastructure`() {
        val databaseType = Regex("\\b(JdbcTemplate|DSLContext|EntityManager|DataSource)\\b")
        val violations =
            kotlinFiles().filter { path ->
                "infrastructure" !in path.map { it.toString() } && databaseType.containsMatchIn(Files.readString(path))
            }
        assertTrue(violations.isEmpty(), violations.joinToString("\n"))
    }

    @Test
    fun `types use imports instead of fully qualified references`() {
        val qualifiedType = Regex("\\b(?:com|org|java|javax|jakarta|tools|kotlin)(?:\\.[a-z_][a-zA-Z0-9_]*)*\\.[A-Z][a-zA-Z0-9_]*")
        val violations =
            Files.walk(Path.of("src")).use { paths ->
                paths.filter { it.toString().endsWith(".kt") }.toList().flatMap { path ->
                    Files.readAllLines(path).mapIndexedNotNull { index, line ->
                        val code = line.trimStart()
                        if (!code.startsWith("package ") && !code.startsWith("import ") && qualifiedType.containsMatchIn(code)) {
                            "$path:${index + 1}"
                        } else {
                            null
                        }
                    }
                }
            }
        assertTrue(violations.isEmpty(), violations.joinToString("\n"))
    }

    private fun kotlinFiles(): List<Path> =
        Files.walk(sourceRoot).use { paths ->
            paths.filter { it.toString().endsWith(".kt") }.toList()
        }
}
