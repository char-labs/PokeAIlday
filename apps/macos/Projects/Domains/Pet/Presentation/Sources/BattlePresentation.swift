import Foundation
import PetDomain

public struct BattlePresentation: Codable, Sendable, Identifiable {
    public let id: UUID
    public let player: GamePokemon
    public let opponent: GamePokemon
    public let events: [BattleVisualEvent]

    public init(id: UUID, player: GamePokemon, opponent: GamePokemon, events: [BattleVisualEvent]) {
        self.id = id; self.player = player; self.opponent = opponent; self.events = events
    }

    public var isPlayable: Bool {
        !events.isEmpty && events.count <= 24 && events.allSatisfy {
            ["move", "capture", "recovery", "faint", "stat", "status"].contains($0.kind) && ["player", "opponent"].contains($0.side)
            && $0.maxHP > 0 && (0...$0.maxHP).contains($0.hpBefore) && (0...$0.maxHP).contains($0.hpAfter)
            && ($0.kind != "capture" || ($0.shakes.map { (0...4).contains($0) } == true && $0.caught == ($0.shakes == 4)))
        }
    }
}

public struct BattleVisualEvent: Codable, Sendable {
    public let kind: String
    public let side: String
    public let hpBefore: Int
    public let hpAfter: Int
    public let maxHP: Int
    public let move: String?
    public let shakes: Int?
    public let caught: Bool?
    public let message: String?
    public let effectiveness: Int?
    public let critical: Bool?
    public let missed: Bool?
    public let stat: String?
    public let stages: Int?
    public init(kind: String, side: String, hpBefore: Int, hpAfter: Int, maxHP: Int,
                move: String? = nil, shakes: Int? = nil, caught: Bool? = nil,
                message: String? = nil, effectiveness: Int? = nil, critical: Bool? = nil, missed: Bool? = nil,
                stat: String? = nil, stages: Int? = nil) {
        self.kind = kind; self.side = side; self.hpBefore = hpBefore; self.hpAfter = hpAfter
        self.maxHP = maxHP; self.move = move; self.shakes = shakes; self.caught = caught
        self.message = message; self.effectiveness = effectiveness; self.critical = critical; self.missed = missed
        self.stat = stat; self.stages = stages
    }
}

public struct BattlePlaybackGate {
    private var seen: [UUID] = []
    public init() {}
    public mutating func claim(_ id: UUID) -> Bool {
        guard !seen.contains(id) else { return false }
        seen.append(id)
        if seen.count > 256 { seen.removeFirst() }
        return true
    }
}
