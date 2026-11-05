package com.pokeailday.distribution.api

import com.pokeailday.distribution.api.response.AppUpdateResponse

interface AppUpdateQuery {
    fun check(
        platform: String,
        osVersion: String,
        architecture: String,
        build: Long,
        channel: String,
    ): AppUpdateResponse
}
