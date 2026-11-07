/// Exact raw-battle carry alongside the product's unchanged100-point levels.
/// A changed normalized snapshot (for example token growth) resynchronizes from
/// the visible progress; matching snapshots retain every unconverted raw point.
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

    public static func applying(amount: Int, species: String, level: Int,
                                normalizedExperience: Int, previous: Self?) -> Result? {
        guard amount > 0, (1...100).contains(level),
              let dex = KantoSpecies.species(named:species)?.dexNumber,
              let record = BattleExperienceCatalog.species(dex:dex),
              let table = BattleExperienceCatalog.definition.growthTables[record.growthRate], table.count == 101 else { return nil }
        if level == 100 {
            return Result(normalizedExperience:10_000,progress:Self(snapshotNormalizedExperience:10_000,
                level:100,rawWithinLevel:0,growthRate:record.growthRate,levelSpan:0))
        }
        var currentLevel = level
        var span = table[currentLevel + 1] - table[currentLevel]
        guard span > 0 else { return nil }
        var raw: Int
        if let previous, previous.snapshotNormalizedExperience == normalizedExperience,
           previous.level == level, previous.growthRate == record.growthRate, previous.levelSpan == span,
           (0..<span).contains(previous.rawWithinLevel) {
            raw = previous.rawWithinLevel
        } else {
            let visible = min(99,max(0,min(10_000,max(0,normalizedExperience)) - level * 100))
            raw = span * visible / 100
        }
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
            growthRate:record.growthRate,levelSpan:currentLevel == 100 ? 0 : span)
        return Result(normalizedExperience:normalized,progress:progress)
    }
}
