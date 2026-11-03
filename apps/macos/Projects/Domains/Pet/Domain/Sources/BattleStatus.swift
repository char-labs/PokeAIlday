import Foundation

/// A non-volatile status condition. `nil` represents a healthy Pokémon so old saves stay compact.
public enum BattleStatus: String, CaseIterable, Codable, Equatable, Sendable {
    case sleep
    case freeze
    case paralysis
    case burn
    case poison

    public var displayName: String {
        switch self {
        case .sleep: "잠듦"
        case .freeze: "얼음"
        case .paralysis: "마비"
        case .burn: "화상"
        case .poison: "독"
        }
    }
}
