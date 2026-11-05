package com.pokeaildaytests.architecture

import com.pokeailday.PokeAIldayApplication
import com.pokeailday.battle.api.HgssCombatEngine
import com.pokeailday.battle.domain.Battle
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.catalog.infrastructure.persistence.query.JooqWildCatalog
import com.pokeailday.distribution.api.AppUpdateQuery
import com.pokeailday.gamesync.api.event.GameSaveChanged
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.application.GameCommandService
import com.pokeailday.identity.application.DeviceSessionService
import com.pokeailday.platform.events.FailedModuleEventRecovery
import com.pokeailday.platform.persistence.BaseEntity
import com.pokeailday.realtime.infrastructure.persistence.JooqSaveVersionProjection
import com.tngtech.archunit.core.importer.ImportOption
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.springframework.modulith.core.ApplicationModules

class ModulithArchitectureTests {
    @Test
    fun `application modules respect their declared boundaries`() {
        ApplicationModules.of(PokeAIldayApplication::class.java).verify()
    }

    @Test
    fun `module scoped test sources respect the same boundaries`() {
        ApplicationModules.of(PokeAIldayApplication::class.java, ImportOption { true }).verify()
    }

    @Test
    fun `all modules remain closed and named API contracts are discoverable`() {
        val modules = ApplicationModules.of(PokeAIldayApplication::class.java)
        assertEquals(
            setOf(
                "distribution",
                "battle",
                "catalog",
                "gamesync",
                "identity",
                "matchmaking",
                "platform",
                "progression",
                "realtime",
                "roster",
                "usage",
            ),
            modules.map { it.identifier.toString() }.toSet(),
        )
        modules.forEach { assertFalse(it.isOpen, "${it.identifier} must remain closed") }

        val contracts =
            listOf(
                Triple("distribution", "api", AppUpdateQuery::class.java),
                Triple("catalog", "api", WildCatalog::class.java),
                Triple("battle", "api", HgssCombatEngine::class.java),
                Triple("gamesync", "events", GameSaveChanged::class.java),
                Triple("platform", "persistence", BaseEntity::class.java),
            )
        contracts.forEach { (moduleName, contract, type) ->
            val module = modules.getModuleByName(moduleName).orElseThrow()
            val namedInterface = module.namedInterfaces.getByName(contract).orElseThrow()
            assertTrue(
                namedInterface.contains(type),
                "$moduleName :: $contract must expose ${type.name}",
            )
        }
        val internals =
            listOf(
                "catalog" to JooqWildCatalog::class.java,
                "battle" to Battle::class.java,
                "gamesync" to GameCommandService::class.java,
                "gamesync" to SaveWriteRequest::class.java,
                "identity" to DeviceSessionService::class.java,
                "platform" to FailedModuleEventRecovery::class.java,
                "realtime" to JooqSaveVersionProjection::class.java,
            )
        internals.forEach { (moduleName, type) ->
            assertFalse(modules.getModuleByName(moduleName).orElseThrow().isExposed(type), "${type.name} must remain internal")
        }
    }
}
