package com.pokeailday.platform.events

import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Configuration
import org.springframework.scheduling.annotation.EnableAsync
import org.springframework.scheduling.annotation.EnableScheduling
import org.springframework.scheduling.concurrent.ThreadPoolTaskExecutor

@Configuration(proxyBeanMethods = false)
@EnableAsync
@EnableScheduling
class ModuleEventConfiguration {
    @Bean(name = ["applicationTaskExecutor", "taskExecutor"], destroyMethod = "shutdown")
    fun applicationTaskExecutor(): ThreadPoolTaskExecutor =
        ThreadPoolTaskExecutor().apply {
            corePoolSize = 4
            maxPoolSize = 4
            queueCapacity = 256
            setThreadNamePrefix("module-event-")
            setThreadFactory(Thread.ofVirtual().name("module-event-", 0).factory())
            setWaitForTasksToCompleteOnShutdown(true)
            setAwaitTerminationSeconds(30)
        }
}
