package com.pokeailday.gamesync.infrastructure

import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.springframework.transaction.support.TransactionSynchronization
import org.springframework.transaction.support.TransactionSynchronizationManager
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class GameSaveTransactionLockTest {
    @Test
    fun `lock requires an active transaction`() {
        assertThrows(IllegalStateException::class.java) { GameSaveTransactionLock().acquire(UUID.randomUUID()) }
    }

    @Test
    fun `virtual threads serialize until commit and rollback completion`() {
        for (status in listOf(TransactionSynchronization.STATUS_COMMITTED, TransactionSynchronization.STATUS_ROLLED_BACK)) {
            val locks = GameSaveTransactionLock()
            val owner = UUID.randomUUID()
            val acquired = CountDownLatch(1)
            val release = CountDownLatch(1)
            Executors.newVirtualThreadPerTaskExecutor().use { executor ->
                val first =
                    executor.submit {
                        transaction(status) {
                            locks.acquire(owner)
                            locks.acquire(owner)
                            acquired.countDown()
                            check(release.await(10, TimeUnit.SECONDS))
                        }
                    }
                try {
                    assertTrue(acquired.await(10, TimeUnit.SECONDS))
                    val started = CountDownLatch(1)
                    val second =
                        executor.submit<Boolean> {
                            transaction(status) {
                                started.countDown()
                                locks.acquire(owner)
                                Thread.currentThread().isVirtual
                            }
                        }
                    assertTrue(started.await(10, TimeUnit.SECONDS))
                    assertFalse(second.isDone)
                    release.countDown()
                    first.get(10, TimeUnit.SECONDS)
                    assertTrue(second.get(10, TimeUnit.SECONDS))
                } finally {
                    release.countDown()
                }
            }
        }
    }

    private fun <T> transaction(
        status: Int,
        action: () -> T,
    ): T {
        TransactionSynchronizationManager.setActualTransactionActive(true)
        TransactionSynchronizationManager.initSynchronization()
        try {
            return action()
        } finally {
            val callbacks = TransactionSynchronizationManager.getSynchronizations()
            TransactionSynchronizationManager.clearSynchronization()
            try {
                callbacks.forEach { it.afterCompletion(status) }
            } finally {
                TransactionSynchronizationManager.setActualTransactionActive(false)
            }
        }
    }
}
