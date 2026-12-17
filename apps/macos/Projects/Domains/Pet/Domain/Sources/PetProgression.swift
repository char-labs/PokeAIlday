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

    /// Kadabra, Machoke, Graveler and Haunter reach their last stage only by trade; Onix, Scyther, Seadra, Slowpoke,
    /// Poliwhirl and Porygon by trade while holding their item.
    public var isByTrade: Bool {
        guard let source = KantoSpecies.species(named: sourceSpeciesName) else { return false }
        if source.tradeEvolution?.name == targetSpeciesName { return true }
        return KantoSpecies.heldItemTradeEvolutions[source.dexNumber].flatMap { KantoSpecies.species(dexNumber: $0.target) }?.name
            == targetSpeciesName
    }

    /// The held item this evolution uses up (King's Rock, Metal Coat, Dragon Scale, Up-Grade).
    var consumedHeldItem: String? {
        guard let source = KantoSpecies.species(named: sourceSpeciesName),
              let route = KantoSpecies.heldItemTradeEvolutions[source.dexNumber],
              KantoSpecies.species(dexNumber: route.target)?.name == targetSpeciesName else { return nil }
        return route.item.heldID
    }
}

public enum PetProgressionEvent: Equatable, Sendable {
    case leveledUp(to: Int)
    case evolutionAvailable(PendingEvolution)
    case evolved(from: String, to: String, atLevel: Int)
    case learnedMove(String, atLevel: Int)
}

public struct PetProgression: Codable, Equatable, Sendable {
    /// What Tyrogue's evolution compares: the stats of the new level, from the Pokémon's IVs, nature and EVs.
    /// `GamePokemon.refreshLocalStats` keeps it current; nil (server or older Pokémon) compares base stats.
    struct EvolutionStats: Codable, Equatable, Sendable {
        let ivs: [Int]
        let nature: String
        let effortValues: [Int]?
    }

    public private(set) var profile: PetProfile
    public private(set) var learnedMoves: [String]
    public private(set) var pendingEvolution: PendingEvolution?
    public private(set) var processedTokenCount: Int
    public private(set) var battleExperienceProgress: BattleExperienceProgress?
    var evolutionStats: EvolutionStats?
    /// Friendship (0-255, Johto stage 3). nil: a Pokémon from before it, read as `grownFriendship`.
    public internal(set) var friendship: Int?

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
        return advanceUntilDecision(now: now)
    }

    public mutating func applyTotalTokenCount(_ totalTokenCount: Int) -> [PetProgressionEvent] {
        guard totalTokenCount > processedTokenCount else { return [] }
        let events = applyTokenDelta(totalTokenCount - processedTokenCount)
        processedTokenCount = totalTokenCount
        return events
    }

    /// Desktop activity is a separate, bounded reward, never reported as measured tokens.
    mutating func applyLocalExperience(_ amount: Int, now: Date = Date()) {
        guard amount > 0, profile.level < 100 else { return }
        profile = PetProfile(speciesName: profile.speciesName, level: profile.level,
                             experience: min(10_000, profile.experience + amount))
        enqueueLevelUps(through: min(100, profile.experience / 100))
        _ = advanceUntilDecision(now: now)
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
    mutating func settleBattleLevelUps(now: Date = Date()) {
        enqueueLevelUps(through:min(100,profile.experience / 100))
        while let level = queuedLevelUps.first {
            queuedLevelUps.removeFirst()
            profile = PetProfile(speciesName:profile.speciesName,level:level,experience:max(profile.experience,level * 100))
            raiseFriendshipForLevelUp()
            if pendingEvolution == nil, !suppressesEvolutionForCurrentBatch,
               let evolution = evolution(for:profile.speciesName,at:level,now:now) {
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

    public mutating func advanceUntilDecision(now: Date = Date()) -> [PetProgressionEvent] {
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
            raiseFriendshipForLevelUp()

            if !suppressesEvolutionForCurrentBatch,
               let evolution = evolution(for: profile.speciesName, at: level, now: now) {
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
    mutating func arriveByTrade(holding heldItem: String? = nil) {
        friendship = Self.baseFriendship(of: profile.speciesName)
        pendingEvolution = nil
        queuedLevelUps = []
        suppressesEvolutionForCurrentBatch = false
        guard let target = KantoSpecies.species(named: profile.speciesName)?.tradeEvolution(holding: heldItem) else { return }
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

    private func evolution(for speciesName: String, at level: Int, now: Date) -> PendingEvolution? {
        guard let species = KantoSpecies.species(named: speciesName),
              let targetDex = levelUpTarget(of: species, at: level, now: now),
              let targetSpecies = KantoSpecies.species(dexNumber: targetDex) else {
            return nil
        }
        return PendingEvolution(
            sourceSpeciesName: species.name,
            targetSpeciesName: targetSpecies.name,
            level: level
        )
    }

    // MARK: Friendship

    /// `personal.json` base friendship where it is not 70.
    private static let baseFriendshipByDex: [Int: Int] = Dictionary(uniqueKeysWithValues:
        [35, 36, 113, 173, 242].map { ($0, 140) } + [150, 249, 250].map { ($0, 0) } + [151, 251].map { ($0, 100) }
        + [144, 145, 146, 147, 148, 149, 197, 198, 200, 215, 228, 229, 243, 244, 245, 246, 247, 248].map { ($0, 35) })

    public static func baseFriendship(of speciesName: String) -> Int {
        KantoSpecies.species(named: speciesName).flatMap { baseFriendshipByDex[$0.dexNumber] } ?? 70
    }

    /// `sFriendshipModTable` tiers: 0-99, 100-199, 200-255.
    static func friendshipChange(_ current: Int, low: Int, middle: Int, high: Int) -> Int {
        min(255, max(0, current + (current < 100 ? low : current < 200 ? middle : high)))
    }

    /// User decision 2026-12-17: a Pokémon from before friendship counts every level since Lv.5 as a level-up.
    static func grownFriendship(species: String, level: Int) -> Int {
        guard level > 5 else { return baseFriendship(of: species) }
        return (6...level).reduce(baseFriendship(of: species)) { value, _ in friendshipChange(value, low: 5, middle: 3, high: 2) }
    }

    public var currentFriendship: Int { friendship ?? Self.grownFriendship(species: profile.speciesName, level: profile.level) }

    mutating func changeFriendship(low: Int, middle: Int, high: Int) {
        friendship = Self.friendshipChange(currentFriendship, low: low, middle: middle, high: high)
    }

    /// `FRIENDSHIP_EVENT_GROW_LEVEL`. A Pokémon without a stored value already counts this level in `grownFriendship`.
    private mutating func raiseFriendshipForLevelUp() {
        guard friendship != nil else { return }
        changeFriendship(low: 5, middle: 3, high: 2)
    }

    /// HGSS EVO_FRIENDSHIP (220 or more): Golbat, Chansey, Pichu, Cleffa, Igglybuff, Togepi. Eevee by the hour below.
    static let friendshipEvolutions: [Int: Int] = [42: 169, 113: 242, 172: 25, 173: 35, 174: 39, 175: 176]

    /// `EVO_FRIENDSHIP_DAY`/`_NIGHT`: night is 20:00-03:59 (`IsNighttime`, `GF_RTC_GetTimeOfDayByHour`), Mac local time.
    static func isNight(_ date: Date) -> Bool {
        let hour = Calendar.current.component(.hour, from: date)
        return hour >= 20 || hour < 4
    }

    private func levelUpTarget(of species: KantoSpecies, at level: Int, now: Date) -> Int? {
        if currentFriendship >= 220 {
            if let target = Self.friendshipEvolutions[species.dexNumber] { return target }
            if species.dexNumber == 133 { return Self.isNight(now) ? 197 : 196 }
        }
        if let evolution = species.evolution { return level >= evolution.minimumLevel ? evolution.targetDexNumber : nil }
        // Tyrogue: `EVO_LEVEL_ATK_GT_DEF` Hitmonlee, `_LT_` Hitmonchan, `_EQ_` Hitmontop, all at Lv.20.
        guard species.dexNumber == 236, level >= 20,
              let entry = LocalBattleCatalog.stats.species.first(where: { $0.dexNumber == 236 }) else { return nil }
        var stats = entry.baseStats
        if let evolutionStats, let nature = LocalBattleCatalog.stats.natures.first(where: { $0.name == evolutionStats.nature }) {
            stats = GamePokemon.localStats(base: entry.baseStats, ivs: evolutionStats.ivs, evs: evolutionStats.effortValues,
                                           nature: nature, level: level)
        }
        return stats[1] > stats[2] ? 106 : stats[1] < stats[2] ? 107 : 237
    }

    private func moves(for speciesName: String, at level: Int) -> [String] {
        guard speciesName == "Charizard", level == 36 else { return [] }
        return ["Wing Attack"]
    }
}
