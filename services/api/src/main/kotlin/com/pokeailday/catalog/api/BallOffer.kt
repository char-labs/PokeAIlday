package com.pokeailday.catalog.api

data class BallOffer(
    val id: String,
    val name: String,
    val price: Int,
    val requiredBadges: Int,
    val requiredLevel: Int,
    val multiplierTenths: Int,
)
