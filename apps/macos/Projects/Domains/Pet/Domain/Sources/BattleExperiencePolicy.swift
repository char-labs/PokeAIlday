/// Local battle rewards and original HGSS species growth intervals. The caller owns
/// conversion into the product's existing100-point level and token policy.
public enum BattleExperiencePolicy {
    /// Lv.100 participants remain in the divisor. The caller skips their award.
    /// `halved`: an Exp. Share is held, so this group shares half the pool (`battle_command.c:1249-1258`).
    /// `trainerBonus: false` leaves out the trainer ×1.5, for a caller that adds a Pokémon's shares first.
    public static func share(defeatedDex: Int, level: Int, isTrainer: Bool, participants: Int,
                             captureHP: (current: Int, maximum: Int)? = nil, halved: Bool = false,
                             trainerBonus: Bool = true) -> Int {
        guard (1...100).contains(level), participants > 0,
              let species = BattleExperienceCatalog.species(dex:defeatedDex) else { return 0 }
        let divisor = halved ? 2 : 1
        let total = species.baseExperienceYield * level / 7 / (isTrainer ? divisor : 1)
        if isTrainer {
            // HGSS truncates the share before applying the trainer multiplier.
            let share = max(1, total / participants)
            return trainerBonus ? share * 150 / 100 : share
        }
        // Truncate the boosted pool, then round each share (65 / 2 → 33 each).
        let wildTotal = total * 125 / 100 / divisor
        if let hp = captureHP {
            guard hp.current > 0, hp.current < hp.maximum else { return 0 }
            // Use the exact HP counts and round only the final participant share.
            let scaledTotal = Double(wildTotal) * Double(hp.maximum - hp.current)
            let share = scaledTotal / (Double(hp.maximum) * Double(participants))
            return max(1, Int(share.rounded()))
        }
        return max(1, (wildTotal + participants / 2) / participants)
    }

    public static func levelSpan(species: String, level: Int) -> Int? {
        guard (1..<100).contains(level), let dex = KantoSpecies.species(named:species)?.dexNumber,
              let record = BattleExperienceCatalog.species(dex:dex),
              let table = BattleExperienceCatalog.definition.growthTables[record.growthRate] else { return nil }
        return table[level + 1] - table[level]
    }
}
