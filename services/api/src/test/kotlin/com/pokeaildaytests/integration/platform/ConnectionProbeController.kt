package com.pokeaildaytests.integration.platform

import jakarta.persistence.EntityManager
import org.jooq.DSLContext
import org.springframework.transaction.support.TransactionTemplate
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RestController

/** Test-only reproduction of a JPA transaction followed by a jOOQ read in the same HTTP request. */
@RestController
class ConnectionProbeController(
    private val transactions: TransactionTemplate,
    private val entityManager: EntityManager,
    private val dsl: DSLContext,
) {
    @GetMapping("/connection-probe")
    fun probe(): Int {
        transactions.executeWithoutResult { entityManager.createNativeQuery("SELECT 1", Int::class.java).singleResult }
        return dsl.selectOne().fetchOne()!!.value1()
    }
}
