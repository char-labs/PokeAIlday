/// Local KO rewards and original HGSS species growth intervals. The caller owns
/// conversion into the product's existing100-point level and token policy.
public enum BattleExperiencePolicy {
    /// Lv.100 participants remain in the divisor. The caller skips their award.
    public static func share(defeatedDex: Int, level: Int, isTrainer: Bool, participants: Int) -> Int {
        guard (1...100).contains(level), participants > 0,
              let species = BattleExperienceCatalog.species(dex:defeatedDex) else { return 0 }
        let total = species.baseExperienceYield * level / 7
        if isTrainer {
            // HGSS truncates the share before applying the trainer multiplier.
            let share = max(1, total / participants)
            return share * 150 / 100
        }
        // Truncate the boosted pool, then round each share (65 / 2 → 33 each).
        let wildTotal = total * 125 / 100
        return max(1, (wildTotal + participants / 2) / participants)
    }

    public static func levelSpan(species: String, level: Int) -> Int? {
        guard (1..<100).contains(level), let dex = KantoSpecies.species(named:species)?.dexNumber,
              let record = BattleExperienceCatalog.species(dex:dex),
              let table = BattleExperienceCatalog.definition.growthTables[record.growthRate] else { return nil }
        return table[level + 1] - table[level]
    }
}
