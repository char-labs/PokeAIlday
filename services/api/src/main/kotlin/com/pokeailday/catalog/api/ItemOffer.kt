package com.pokeailday.catalog.api

data class ItemOffer(
    val id: String,
    val name: String,
    val price: Int,
    val requiredBadges: Int,
    val requiredLevel: Int,
    val healingHP: Int,
    val ppRestore: Int,
    val curesStatus: String,
    val ppUp: Boolean,
)
