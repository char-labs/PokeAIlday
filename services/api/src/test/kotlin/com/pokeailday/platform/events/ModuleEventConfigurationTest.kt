package com.pokeailday.platform.events

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.springframework.core.task.TaskRejectedException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

class ModuleEventConfigurationTest {
    @Test
    fun `event executor uses virtual threads and rejects work beyond its bound`() {
        val started = CountDownLatch(4)
        val release = CountDownLatch(1)
        val virtualTasks = AtomicInteger()
        ModuleEventConfiguration().applicationTaskExecutor().use { executor ->
            try {
                repeat(4) {
                    executor.execute {
                        if (Thread.currentThread().isVirtual) virtualTasks.incrementAndGet()
                        started.countDown()
                        check(release.await(10, TimeUnit.SECONDS))
                    }
                }
                assertTrue(started.await(10, TimeUnit.SECONDS))
                assertEquals(4, virtualTasks.get())
                assertThrows(TaskRejectedException::class.java) { executor.execute { error("Must not execute") } }
            } finally {
                release.countDown()
            }
        }
    }
}
