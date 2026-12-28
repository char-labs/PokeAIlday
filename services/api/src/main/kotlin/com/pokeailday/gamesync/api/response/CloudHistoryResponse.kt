package com.pokeailday.gamesync.api.response

data class CloudHistoryResponse(
    val onlineWins: Int,
    val onlineLosses: Int,
    val onlineDraws: Int,
    val rematchWins: Int,
    val leagueWins: Int,
)
