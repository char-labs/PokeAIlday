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
    fun `event executor absorbs bounded bursts then rejects without running in the caller`() {
        val started = CountDownLatch(4)
        val release = CountDownLatch(1)
        val completed = AtomicInteger()
        val executor = ModuleEventConfiguration().applicationTaskExecutor()
        executor.initialize()
        try {
            try {
                repeat(4) {
                    executor.execute {
                        started.countDown()
                        check(release.await(10, TimeUnit.SECONDS))
                        completed.incrementAndGet()
                    }
                }
                assertTrue(started.await(10, TimeUnit.SECONDS))
                repeat(256) { executor.execute { completed.incrementAndGet() } }
                assertEquals(256, executor.threadPoolExecutor.queue.size)
                assertThrows(TaskRejectedException::class.java) { executor.execute { error("Must not execute") } }
            } finally {
                release.countDown()
            }
        } finally {
            executor.shutdown()
        }
        assertEquals(260, completed.get())
    }
}
