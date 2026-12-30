package com.pokeailday.identity

import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Configuration
import org.springframework.http.client.JdkClientHttpRequestFactory
import org.springframework.web.client.RestClient
import java.net.http.HttpClient
import java.time.Duration

@Configuration(proxyBeanMethods = false)
class OAuthClients {
    @Bean
    fun oauthHttp(): RestClient {
        val client = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build()
        val factory = JdkClientHttpRequestFactory(client).apply { setReadTimeout(Duration.ofSeconds(10)) }
        return RestClient.builder().requestFactory(factory).build()
    }
}
