package com.pokeailday.platform.events

import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Configuration
import org.springframework.core.task.SimpleAsyncTaskExecutor
import org.springframework.scheduling.annotation.EnableAsync
import org.springframework.scheduling.annotation.EnableScheduling

@Configuration(proxyBeanMethods = false)
@EnableAsync
@EnableScheduling
class ModuleEventConfiguration {
    @Bean(name = ["applicationTaskExecutor", "taskExecutor"], destroyMethod = "close")
    fun applicationTaskExecutor(): SimpleAsyncTaskExecutor =
        SimpleAsyncTaskExecutor("module-event-").apply {
            setVirtualThreads(true)
            setConcurrencyLimit(4)
            setRejectTasksWhenLimitReached(true)
            setTaskTerminationTimeout(30_000)
        }
}
