import Foundation

public enum GymBattleOutcome: String, Codable, Equatable, Sendable {
    case victory
    case defeat
}

/// Immutable boundary object emitted by a future gym-battle engine or server adapter.
public struct GymBattleResult: Codable, Equatable, Sendable {
    public let badge: GymBadge
    public let outcome: GymBattleOutcome
    public let resolvedAt: Date

    public init(badge: GymBadge, outcome: GymBattleOutcome, resolvedAt: Date = Date()) {
        self.badge = badge
        self.outcome = outcome
        self.resolvedAt = resolvedAt
    }
}
