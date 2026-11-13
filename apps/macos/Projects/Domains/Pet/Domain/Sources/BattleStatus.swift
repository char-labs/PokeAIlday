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
        case .sleep: L10n.t("잠듦")
        case .freeze: L10n.t("얼음")
        case .paralysis: L10n.t("마비")
        case .burn: L10n.t("화상")
        case .poison: L10n.t("독")
        }
    }
}
