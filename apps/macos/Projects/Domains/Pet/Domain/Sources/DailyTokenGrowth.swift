import Foundation

enum TokenUsageBucket {
    static func classify(_ tokens: Int) -> String {
        switch tokens {
        case ..<10_000: "under_10000"
        case ..<40_000: "10000_to_39999"
        case ..<100_000: "40000_to_99999"
        case ..<500_000: "100000_to_499999"
        default: "500000_or_more"
        }
    }
}

/// A single open day of token-derived growth. Only bucketed summaries leave the save.
public struct DailyTokenGrowth: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        let pokemonID: UUID
        public let eventID: UUID
        public let speciesID: Int
        public let startingLevel: Int
        var tokens: Int
        public internal(set) var xpGained: Int

        public var tokenUsageBucket: String { TokenUsageBucket.classify(tokens) }
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 9 * 3_600)!
        return calendar
    }()

    private let start: Date
    public private(set) var entries: [Entry] = []
    private var end: Date { start.addingTimeInterval(86_400) }
    public var occurredAt: Date { end.addingTimeInterval(-1) }
    public var dayLabel: String {
        start.formatted(Date.ISO8601FormatStyle(timeZone: Self.calendar.timeZone).year().month().day().dateSeparator(.dash))
    }

    init(at now: Date) { start = Self.calendar.startOfDay(for: now) }

    func hasEnded(at now: Date) -> Bool { now >= end }

    mutating func record(pokemonID: UUID, speciesID: Int, startingLevel: Int, tokens: Int, xpGained: Int, at now: Date) {
        guard now >= start, !hasEnded(at: now) else { return }
        if let index = entries.firstIndex(where: { $0.pokemonID == pokemonID && $0.speciesID == speciesID }) {
            entries[index].tokens += tokens
            entries[index].xpGained += xpGained
        } else {
            entries.append(Entry(pokemonID: pokemonID, eventID: UUID(), speciesID: speciesID, startingLevel: startingLevel,
                                 tokens: tokens, xpGained: xpGained))
        }
    }
}

extension TrainerGame {
    public func hasCompletedDailyTokenGrowth(at now: Date) -> Bool {
        dailyTokenGrowth?.hasEnded(at: now) == true
    }

    public mutating func takeCompletedDailyTokenGrowth(at now: Date) -> DailyTokenGrowth? {
        guard hasCompletedDailyTokenGrowth(at: now) else { return nil }
        let completed = dailyTokenGrowth
        dailyTokenGrowth = nil
        return completed
    }

    public mutating func recordTokenGrowth(for recipient: GamePokemon, tokens: Int, at now: Date) {
        let before = recipient.progression.profile
        guard tokens > 0, let progression = pokemon.first(where: { $0.id == recipient.id })?.progression,
              let species = KantoSpecies.species(named: before.speciesName) else { return }
        let xpGained = max(0, progression.profile.experience - before.experience)
        if dailyTokenGrowth == nil { dailyTokenGrowth = DailyTokenGrowth(at: now) }
        dailyTokenGrowth?.record(pokemonID: recipient.id, speciesID: species.dexNumber, startingLevel: before.level,
                                 tokens: tokens, xpGained: xpGained, at: now)
        let unlockedSpeciesID = progression.pendingEvolution.flatMap { pending in
            xpGained > 0 && pending != recipient.progression.pendingEvolution
                ? KantoSpecies.species(named: pending.targetSpeciesName)?.dexNumber : nil
        }
        if tokenGrowthWindows == nil { tokenGrowthWindows = TokenGrowthWindows() }
        tokenGrowthWindows?.record(pokemonID: recipient.id, speciesID: species.dexNumber, level: before.level,
                                   tokens: tokens, xpGained: xpGained, unlockedSpeciesID: unlockedSpeciesID, at: now)
    }
}
