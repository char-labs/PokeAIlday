import Foundation

/// Current opponent stays in BattleState.wild for compatibility with the shared renderer.
public struct GymChallenge: Codable, Equatable, Sendable {
    public let gymId: String
    public let rulesVersion: String
    public var remainingOpponents: [GamePokemon]
    public let opponentCount: Int
    public var battlefieldPalette: Int?
    public var awaitingSwitch: Bool
    public var playerStatusConditions: [String: [String: Int]]?
    // A missing phase is also the starting state for saves from before trainer dialogue.
    enum LastOpponentDialogue: String, Codable { case appeared, reachedHalfHP }
    var lastOpponentDialogue: LastOpponentDialogue?
    var opponentSleepTurns: [UUID: Int]?

    public init(gymId: String, rulesVersion: String = "kanto-gym-v1", remainingOpponents: [GamePokemon], opponentCount: Int, awaitingSwitch: Bool = false) {
        self.gymId = gymId; self.rulesVersion = rulesVersion
        self.remainingOpponents = remainingOpponents; self.opponentCount = opponentCount
        self.awaitingSwitch = awaitingSwitch
    }

    public var badge: GymBadge? { GymBadge(rawValue: gymId) }
    public var johtoBadge: JohtoGymBadge? { JohtoGymBadge(rawValue: gymId) }
    /// A Kanto or Johto leader rematch: optional, pays the prize only, and costs nothing when lost.
    public var isRematch: Bool { rulesVersion == GymRematch.rulesVersion || rulesVersion == JohtoGym.rematchRulesVersion }
    public var remainingCount: Int { min(opponentCount, remainingOpponents.count + 1) }
}
