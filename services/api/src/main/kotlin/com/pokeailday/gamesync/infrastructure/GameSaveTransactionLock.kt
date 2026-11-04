package com.pokeailday.gamesync.infrastructure

import org.springframework.stereotype.Component
import org.springframework.transaction.support.TransactionSynchronization
import org.springframework.transaction.support.TransactionSynchronizationManager
import java.util.UUID
import java.util.concurrent.locks.ReentrantLock

/** Bounded local contention gate; database locking still coordinates separate instances. */
@Component
class GameSaveTransactionLock {
    private val stripes = Array(256) { ReentrantLock() }

    fun acquire(userId: UUID) {
        check(TransactionSynchronizationManager.isActualTransactionActive()) { "A transaction is required" }
        check(TransactionSynchronizationManager.isSynchronizationActive()) { "Transaction synchronization is required" }
        val lock = stripes[userId.hashCode() and (stripes.size - 1)]
        lock.lockInterruptibly()
        try {
            TransactionSynchronizationManager.registerSynchronization(
                object : TransactionSynchronization {
                    override fun afterCompletion(status: Int) {
                        lock.unlock()
                    }
                },
            )
        } catch (failure: Throwable) {
            lock.unlock()
            throw failure
        }
    }
}
