package com.pokeailday.catalog.api

data class SpeciesBattleDefinition(
    val dexNumber: Int,
    val types: List<String>,
    val learnset: List<LevelUpMove>,
    val abilities: List<SpeciesAbilitySlot> = emptyList(),
)
