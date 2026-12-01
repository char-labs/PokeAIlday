import Foundation

public struct PendingEvolution: Codable, Equatable, Sendable {
    public let sourceSpeciesName: String
    public let targetSpeciesName: String
    public let level: Int

    public init(sourceSpeciesName: String, targetSpeciesName: String, level: Int) {
        self.sourceSpeciesName = sourceSpeciesName
        self.targetSpeciesName = targetSpeciesName
        self.level = level
    }

    /// Kadabra, Machoke, Graveler and Haunter reach their last stage only by trade.
    public var isByTrade: Bool {
        KantoSpecies.species(named: sourceSpeciesName)?.tradeEvolution?.name == targetSpeciesName
    }
}

public enum PetProgressionEvent: Equatable, Sendable {
    case leveledUp(to: Int)
    case evolutionAvailable(PendingEvolution)
    case evolved(from: String, to: String, atLevel: Int)
    case learnedMove(String, atLevel: Int)
}

public struct PetProgression: Codable, Equatable, Sendable {
    public private(set) var profile: PetProfile
    public private(set) var learnedMoves: [String]
    public private(set) var pendingEvolution: PendingEvolution?
    public private(set) var processedTokenCount: Int
    public private(set) var battleExperienceProgress: BattleExperienceProgress?

    private var queuedLevelUps: [Int]
    private var suppressesEvolutionForCurrentBatch: Bool
    private var remainingTokens: Int?

    public init(profile: PetProfile, learnedMoves: [String] = []) {
        self.profile = profile
        self.learnedMoves = learnedMoves
        pendingEvolution = nil
        processedTokenCount = 0
        queuedLevelUps = []
        suppressesEvolutionForCurrentBatch = false
    }

    /// Original experience units shared by token growth, battle rewards and the summary screen.
    public var experienceOnGrowthCurve: (total: Int, toNextLevel: Int, fraction: Double)? {
        let earnedLevel = min(100, max(profile.level, profile.experience / 100))
        guard let progress = BattleExperienceProgress.current(species: profile.speciesName, level: earnedLevel,
            normalizedExperience: profile.experience, previous: battleExperienceProgress),
            let table = BattleExperienceCatalog.definition.growthTables[progress.growthRate] else { return nil }
        let total = table[earnedLevel] + progress.rawWithinLevel
        if profile.level < earnedLevel { return (total, 0, 1) }
        let span = progress.levelSpan
        let fraction = span > 0 ? Double(progress.rawWithinLevel) / Double(span) : 0
        return (total, span - progress.rawWithinLevel, pendingEvolution != nil && span > 0 ? 1 : fraction)
    }

    public mutating func applyTokenDelta(_ tokenDelta: Int, now: Date = Date()) -> [PetProgressionEvent] {
        guard tokenDelta > 0 else { return [] }
        guard profile.level < 100 else { return [] }
        var tokens = (remainingTokens ?? 0) + tokenDelta
        var earnedExperience = 0
        while profile.experience + earnedExperience < 10_000 {
            let level = max(5, (profile.experience + earnedExperience) / 100)
            let cost = 1_000 * level * level / 25
            guard tokens >= cost else { break }
            tokens -= cost
            earnedExperience += 1
        }
        remainingTokens = profile.experience + earnedExperience >= 10_000 ? 0 : tokens
        guard earnedExperience > 0 else { return [] }

        profile = PetProfile(
            speciesName: profile.speciesName,
            level: profile.level,
            experience: profile.experience + earnedExperience
        )
        enqueueLevelUps(through: min(100, profile.experience / 100))
        return advanceUntilDecision()
    }

    public mutating func applyTotalTokenCount(_ totalTokenCount: Int) -> [PetProgressionEvent] {
        guard totalTokenCount > processedTokenCount else { return [] }
        let events = applyTokenDelta(totalTokenCount - processedTokenCount)
        processedTokenCount = totalTokenCount
        return events
    }

    /// Desktop activity is a separate, bounded reward, never reported as measured tokens.
    mutating func applyLocalExperience(_ amount: Int) {
        guard amount > 0, profile.level < 100 else { return }
        profile = PetProfile(speciesName: profile.speciesName, level: profile.level,
                             experience: min(10_000, profile.experience + amount))
        enqueueLevelUps(through: min(100, profile.experience / 100))
        _ = advanceUntilDecision()
    }

    /// Battle rewards use original raw XP while retaining the product's100-point levels.
    @discardableResult
    public mutating func applyBattleExperience(_ amount: Int) -> Int? {
        guard amount > 0 else { return nil }
        settleBattleLevelUps()
        guard profile.level < 100,
              let result = BattleExperienceProgress.applying(amount:amount,species:profile.speciesName,
                level:profile.level,normalizedExperience:profile.experience,previous:battleExperienceProgress) else { return nil }
        profile = PetProfile(speciesName:profile.speciesName,level:profile.level,experience:result.normalizedExperience)
        battleExperienceProgress = result.progress
        enqueueLevelUps(through:result.progress.level)
        settleBattleLevelUps()
        return amount
    }

    /// Evolution is decided after battle; its first pending decision must not
    /// freeze later earned level-ups, stats, or move-learning eligibility.
    mutating func settleBattleLevelUps() {
        enqueueLevelUps(through:min(100,profile.experience / 100))
        while let level = queuedLevelUps.first {
            queuedLevelUps.removeFirst()
            profile = PetProfile(speciesName:profile.speciesName,level:level,experience:max(profile.experience,level * 100))
            if pendingEvolution == nil, !suppressesEvolutionForCurrentBatch,
               let evolution = evolution(for:profile.speciesName,at:level) {
                pendingEvolution = evolution
            }
            _ = learnMoves(for:profile.speciesName,at:level)
        }
    }

    public mutating func enqueueLevelUps(through targetLevel: Int) {
        guard targetLevel > profile.level else { return }

        if queuedLevelUps.isEmpty, pendingEvolution == nil {
            suppressesEvolutionForCurrentBatch = false
        }

        let lastQueuedLevel = queuedLevelUps.last ?? profile.level
        guard targetLevel > lastQueuedLevel else { return }
        queuedLevelUps.append(contentsOf: (lastQueuedLevel + 1)...targetLevel)
    }

    public mutating func advanceUntilDecision() -> [PetProgressionEvent] {
        guard pendingEvolution == nil else { return [] }

        var events: [PetProgressionEvent] = []
        while let level = queuedLevelUps.first {
            queuedLevelUps.removeFirst()
            profile = PetProfile(
                speciesName: profile.speciesName,
                level: level,
                experience: max(profile.experience, level * 100)
            )
            events.append(.leveledUp(to: level))

            if !suppressesEvolutionForCurrentBatch,
               let evolution = evolution(for: profile.speciesName, at: level) {
                pendingEvolution = evolution
                events.append(.evolutionAvailable(evolution))
                return events
            }

            events.append(contentsOf: learnMoves(for: profile.speciesName, at: level))
        }
        return events
    }

    /// A Pokémon arriving by trade: whatever evolution the other save had queued is dropped (it is not ours to trust),
    /// and a species that evolves by trade waits to evolve here.
    mutating func arriveByTrade() {
        pendingEvolution = nil
        queuedLevelUps = []
        suppressesEvolutionForCurrentBatch = false
        guard let target = KantoSpecies.species(named: profile.speciesName)?.tradeEvolution else { return }
        pendingEvolution = PendingEvolution(sourceSpeciesName: profile.speciesName, targetSpeciesName: target.name, level: profile.level)
    }

    mutating func prepareStoneEvolution(to species: KantoSpecies) {
        pendingEvolution = PendingEvolution(sourceSpeciesName: profile.speciesName, targetSpeciesName: species.name, level: profile.level)
    }

    public mutating func acceptPendingEvolution() -> [PetProgressionEvent] {
        guard let evolution = pendingEvolution else { return [] }

        profile = PetProfile(
            speciesName: evolution.targetSpeciesName,
            level: profile.level,
            experience: profile.experience
        )
        pendingEvolution = nil

        var events: [PetProgressionEvent] = [
            .evolved(from: evolution.sourceSpeciesName, to: evolution.targetSpeciesName, atLevel: evolution.level)
        ]
        events.append(contentsOf: learnMoves(for: evolution.targetSpeciesName, at: evolution.level))
        events.append(contentsOf: advanceUntilDecision())
        return events
    }

    public mutating func cancelPendingEvolution() -> [PetProgressionEvent] {
        guard pendingEvolution != nil else { return [] }

        pendingEvolution = nil
        suppressesEvolutionForCurrentBatch = true
        return advanceUntilDecision()
    }

    private mutating func learnMoves(for speciesName: String, at level: Int) -> [PetProgressionEvent] {
        let moves = moves(for: speciesName, at: level).filter { !learnedMoves.contains($0) }
        learnedMoves.append(contentsOf: moves)
        return moves.map { .learnedMove($0, atLevel: level) }
    }

    private func evolution(for speciesName: String, at level: Int) -> PendingEvolution? {
        guard let species = KantoSpecies.species(named: speciesName),
              let evolution = species.evolution,
              level >= evolution.minimumLevel,
              let targetSpecies = KantoSpecies.species(dexNumber: evolution.targetDexNumber) else {
            return nil
        }
        return PendingEvolution(
            sourceSpeciesName: species.name,
            targetSpeciesName: targetSpecies.name,
            level: level
        )
    }

    private func moves(for speciesName: String, at level: Int) -> [String] {
        guard speciesName == "Charizard", level == 36 else { return [] }
        return ["Wing Attack"]
    }
}
