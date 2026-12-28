package com.pokeailday.catalog.api

data class BattleCatalogRules(
    val sourceRevision: String,
    val generation: Int,
    val versionGroup: String,
    val maximumMoves: Int,
    val moves: List<MoveDefinition>,
    val species: List<SpeciesBattleDefinition>,
    val matchups: List<TypeMatchup>,
    val abilities: List<AbilityDefinition> = emptyList(),
    val cloudSpecies: List<PokemonSpecies> = emptyList(),
) {
    init {
        val handlers =
            setOf(
                "damage",
                "ailment",
                "self-faint",
                "stage",
                "reset-stages",
                "multi",
                "heal",
                "rest",
                "half-hp",
                "fixed-40",
                "double",
                "splash",
                "fixed-level",
                "fixed-20",
                "copy-stages",
                "escape",
                "swap-offense",
                "swap-defense",
                "struggle",
                "minimize",
                "swagger",
                "stockpile",
                "memento",
                "charge",
                "weather",
                "unsupported",
            )
        require(moves.all { it.handler in handlers && it.supported == (it.handler != "unsupported") })
        require(generation == 4 && maximumMoves == 4 && versionGroup == "heartgold-soulsilver")
        val maximum = if (cloudSpecies.isEmpty()) 151 else 251
        require(species.size == maximum && species.map { it.dexNumber }.toSet() == (1..maximum).toSet())
        if (cloudSpecies.isNotEmpty()) {
            require(cloudSpecies.map { it.dexNumber } == (1..maximum).toList())
            require(cloudSpecies.all { it.baseStats.size == 6 && it.baseStats.all { stat -> stat in 1..255 } })
        }
        require(moves.map { it.id }.distinct().size == moves.size && moves.all { it.pp in 1..64 && it.power >= 0 })
        require(matchups.size == 17 * 17 && matchups.all { it.factor in setOf(0, 50, 100, 200) })
        require(species.all { s -> s.types.size in 1..2 && "fairy" !in s.types && s.learnset.all { m -> moves.any { it.id == m.moveId } } })
        require(
            abilities.map { it.id }.distinct().size == abilities.size &&
                abilities.all {
                    it.supported == (it.effect != AbilityEffect.UNSUPPORTED) && it.id > 0 && it.identifier.isNotBlank() &&
                        it.displayName.isNotBlank()
                },
        )
        if (abilities.isNotEmpty()) {
            require(
                species.all { s ->
                    s.abilities.isNotEmpty() && s.abilities
                        .map { it.slot }
                        .distinct()
                        .size == s.abilities.size &&
                        s.abilities.all { it.slot in 1..2 && abilities.any { a -> a.id == it.abilityId } }
                },
            )
        } else {
            require(species.all { it.abilities.isEmpty() })
        }
    }

    fun move(id: Int): MoveDefinition = moves.first { it.id == id }

    fun species(dexNumber: Int): SpeciesBattleDefinition = species.first { it.dexNumber == dexNumber }

    fun effectiveness(
        type: String,
        defending: List<String>,
    ): Int =
        defending.fold(100) { factor, defense ->
            factor * (matchups.firstOrNull { it.attack == type && it.defense == defense }?.factor ?: 100) / 100
        }
}
