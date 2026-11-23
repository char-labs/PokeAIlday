import Foundation

private func durationBucket(_ elapsed: TimeInterval) -> String {
    switch elapsed {
    case ..<300: "under_5m"
    case ..<900: "5m_to_15m"
    case ..<3_600: "15m_to_1h"
    case ..<10_800: "1h_to_3h"
    default: "3h_or_more"
    }
}

public struct TokenGrowthWindow: Codable, Equatable, Sendable {
    let pokemonID: UUID
    public let id: UUID
    public let speciesID: Int
    public let startingLevel: Int
    let startedAt: Date
    public internal(set) var lastAppliedAt: Date
    var tokens = 0
    var hasMultipleSamples = false
    public internal(set) var xpGained = 0
    public internal(set) var unlockedEvolution = false

    func hasEnded(at now: Date) -> Bool {
        now.timeIntervalSince(lastAppliedAt) >= 900 || now.timeIntervalSince(startedAt) >= 10_800
    }

    public var tokenUsageBucket: String { TokenUsageBucket.classify(tokens) }
    public var elapsedBucket: String {
        hasMultipleSamples ? durationBucket(lastAppliedAt.timeIntervalSince(startedAt)) : "single_sample"
    }
}

public struct TokenGrowthEvolutionLink: Codable, Equatable, Sendable {
    let pokemonID: UUID
    public let eventID: UUID
    public let windowID: UUID
    public let fromSpeciesID: Int
    public let toSpeciesID: Int
    let windowStartedAt: Date
    let unlockedAt: Date

    func hasExpired(at now: Date) -> Bool { now.timeIntervalSince(unlockedAt) >= 86_400 }
    public func elapsedBucket(at now: Date) -> String { durationBucket(now.timeIntervalSince(windowStartedAt)) }
}

struct TokenGrowthWindows: Codable, Equatable, Sendable {
    var open: [TokenGrowthWindow] = []
    var evolutionLinks: [TokenGrowthEvolutionLink] = []

    mutating func record(pokemonID: UUID, speciesID: Int, level: Int, tokens: Int, xpGained: Int,
                         unlockedSpeciesID: Int?, at now: Date) {
        let index: Int
        if let existing = open.firstIndex(where: { $0.pokemonID == pokemonID && $0.speciesID == speciesID }) {
            guard now >= open[existing].lastAppliedAt else { return }
            index = existing
            open[index].hasMultipleSamples = true
        } else {
            index = open.count
            open.append(TokenGrowthWindow(pokemonID: pokemonID, id: UUID(), speciesID: speciesID, startingLevel: level,
                                          startedAt: now, lastAppliedAt: now))
        }
        open[index].tokens += tokens
        open[index].xpGained += xpGained
        open[index].lastAppliedAt = now
        if let unlockedSpeciesID {
            open[index].unlockedEvolution = true
            evolutionLinks.removeAll { $0.pokemonID == pokemonID }
            evolutionLinks.append(TokenGrowthEvolutionLink(pokemonID: pokemonID, eventID: UUID(), windowID: open[index].id,
                fromSpeciesID: speciesID, toSpeciesID: unlockedSpeciesID, windowStartedAt: open[index].startedAt, unlockedAt: now))
        }
    }
}

extension TrainerGame {
    public func hasCompletedTokenGrowthWindows(at now: Date) -> Bool {
        guard let tokenGrowthWindows else { return false }
        return tokenGrowthWindows.open.contains { $0.hasEnded(at: now) }
            || tokenGrowthWindows.evolutionLinks.contains { $0.hasExpired(at: now) }
    }

    public mutating func takeCompletedTokenGrowthWindows(at now: Date) -> [TokenGrowthWindow] {
        guard hasCompletedTokenGrowthWindows(at: now), var state = tokenGrowthWindows else { return [] }
        let completed = state.open.filter { $0.hasEnded(at: now) }
        state.open.removeAll { $0.hasEnded(at: now) }
        state.evolutionLinks.removeAll { $0.hasExpired(at: now) }
        tokenGrowthWindows = state
        return completed
    }

    public mutating func discardTokenGrowthEvolution(for pokemonID: UUID) {
        tokenGrowthWindows?.evolutionLinks.removeAll { $0.pokemonID == pokemonID }
    }

    public mutating func finishTokenGrowthEvolution(for pokemonID: UUID, from fromSpeciesID: Int, to toSpeciesID: Int, at now: Date)
        -> (window: TokenGrowthWindow?, link: TokenGrowthEvolutionLink?) {
        guard var state = tokenGrowthWindows else { return (nil, nil) }
        let window = state.open.first { $0.pokemonID == pokemonID && $0.speciesID == fromSpeciesID }
        state.open.removeAll { $0.pokemonID == pokemonID && $0.speciesID == fromSpeciesID }
        let link = state.evolutionLinks.first {
            $0.pokemonID == pokemonID && $0.fromSpeciesID == fromSpeciesID && $0.toSpeciesID == toSpeciesID
                && now >= $0.unlockedAt && !$0.hasExpired(at: now)
        }
        state.evolutionLinks.removeAll { $0.pokemonID == pokemonID }
        tokenGrowthWindows = state
        return (window, link)
    }
}
