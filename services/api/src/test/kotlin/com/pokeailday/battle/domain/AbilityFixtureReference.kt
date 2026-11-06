package com.pokeailday.battle.domain
import com.pokeailday.catalog.api.AbilityDefinition
import com.pokeailday.catalog.api.SpeciesAbilitySlot

internal data class AbilityFixtureReference(
    val sourceRevision: String,
    val generation: Int,
    val versionGroup: String,
    val abilities: List<AbilityDefinition>,
    val species: Map<String, List<SpeciesAbilitySlot>>,
    val soundMoves: List<Int>,
)
