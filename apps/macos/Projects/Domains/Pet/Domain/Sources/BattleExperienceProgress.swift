/// Exact raw-battle carry alongside the saved 100-point level progress.
/// Token gains and battle rewards use the same species growth curve.
public struct BattleExperienceProgress: Codable, Equatable, Sendable {
    public let snapshotNormalizedExperience: Int
    public let level: Int
    public let rawWithinLevel: Int
    public let growthRate: String
    public let levelSpan: Int

    public struct Result: Equatable, Sendable {
        public let normalizedExperience: Int
        public let progress: BattleExperienceProgress
    }

    static func current(species: String, level: Int, normalizedExperience: Int, previous: Self?) -> Self? {
        guard (1...100).contains(level),
              let dex = KantoSpecies.species(named: species)?.dexNumber,
              let record = BattleExperienceCatalog.species(dex: dex),
              let table = BattleExperienceCatalog.definition.growthTables[record.growthRate],
              table.count == 101 else { return nil }

        let span = level == 100 ? 0 : table[level + 1] - table[level]
        let percent = min(99, max(0, max(0, normalizedExperience) - level * 100))
        var raw = span * percent / 100
        // Keep exact battle XP between percentage steps when tokens advance the same level.
        if let previous, previous.level == level, previous.growthRate == record.growthRate,
           previous.levelSpan == span, (0..<span).contains(previous.rawWithinLevel),
           previous.snapshotNormalizedExperience <= normalizedExperience {
            let oldPercent = min(99, max(0, max(0, previous.snapshotNormalizedExperience) - level * 100))
            raw = min(span - 1, previous.rawWithinLevel + raw - span * oldPercent / 100)
        }
        return Self(snapshotNormalizedExperience: normalizedExperience, level: level, rawWithinLevel: raw,
                    growthRate: record.growthRate, levelSpan: span)
    }

    public static func applying(amount: Int, species: String, level: Int,
                                normalizedExperience: Int, previous: Self?) -> Result? {
        guard amount > 0, let start = current(species: species, level: level,
            normalizedExperience: normalizedExperience, previous: previous),
            let table = BattleExperienceCatalog.definition.growthTables[start.growthRate] else { return nil }
        var currentLevel = level
        var span = start.levelSpan
        var raw = start.rawWithinLevel
        var remaining = amount
        while currentLevel < 100 {
            let needed = span - raw
            guard remaining >= needed else { raw += remaining; break }
            remaining -= needed
            currentLevel += 1
            raw = 0
            if currentLevel == 100 { break }
            span = table[currentLevel + 1] - table[currentLevel]
            guard span > 0 else { return nil }
        }
        let normalized = currentLevel == 100 ? 10_000 : currentLevel * 100 + raw * 100 / span
        let progress = Self(snapshotNormalizedExperience:normalized,level:currentLevel,rawWithinLevel:raw,
            growthRate:start.growthRate,levelSpan:currentLevel == 100 ? 0 : span)
        return Result(normalizedExperience:normalized,progress:progress)
    }
}
