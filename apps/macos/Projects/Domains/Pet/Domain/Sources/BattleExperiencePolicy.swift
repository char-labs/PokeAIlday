/// Raw HGSS KO rewards and original species growth intervals. The caller owns
/// conversion into the product's existing100-point level and token policy.
public enum BattleExperiencePolicy {
    /// Source battle_command.c1222/6047: equal alive-participant shares first,
    /// minimum1, then the trainer multiplier. Lv100 remains in the divisor;
    /// the caller excludes its award. No held-item/trade bonuses are equipped locally.
    public static func share(defeatedDex: Int, level: Int, isTrainer: Bool, participants: Int) -> Int {
        guard (1...100).contains(level), participants > 0,
              let species = BattleExperienceCatalog.species(dex:defeatedDex) else { return 0 }
        let total = species.baseExperienceYield * level / 7
        let share = max(1,total / participants)
        return isTrainer ? share * 150 / 100 : share
    }

    public static func levelSpan(species: String, level: Int) -> Int? {
        guard (1..<100).contains(level), let dex = KantoSpecies.species(named:species)?.dexNumber,
              let record = BattleExperienceCatalog.species(dex:dex),
              let table = BattleExperienceCatalog.definition.growthTables[record.growthRate] else { return nil }
        return table[level + 1] - table[level]
    }
}
