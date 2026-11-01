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

    private var queuedLevelUps: [Int]
    private var suppressesEvolutionForCurrentBatch: Bool

    public init(profile: PetProfile, learnedMoves: [String] = []) {
        self.profile = profile
        self.learnedMoves = learnedMoves
        pendingEvolution = nil
        queuedLevelUps = []
        suppressesEvolutionForCurrentBatch = false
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
        guard speciesName == "Charmeleon", level >= 36 else { return nil }
        return PendingEvolution(sourceSpeciesName: "Charmeleon", targetSpeciesName: "Charizard", level: level)
    }

    private func moves(for speciesName: String, at level: Int) -> [String] {
        guard speciesName == "Charizard", level == 36 else { return [] }
        return ["Wing Attack"]
    }
}
