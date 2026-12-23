package com.pokeailday.gamesync.application

import com.pokeailday.gamesync.api.response.CloudSaveResponse

sealed interface CloudWriteResult {
    data class Saved(
        val save: CloudSaveResponse,
    ) : CloudWriteResult

    data class Conflict(
        val current: CloudSaveResponse?,
    ) : CloudWriteResult
}
