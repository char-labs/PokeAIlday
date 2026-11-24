import Foundation

/// Shared battle field state. Older saves omit the optional permanent-weather flag.
public struct BattleWeatherState: Codable, Equatable, Sendable {
    public let kind: String
    public let remainingTurns: Int
    public let permanent: Bool?
    static let mountSilverHail = BattleWeatherState(kind: "hail", remainingTurns: 5, permanent: true)

    public init(kind: String, remainingTurns: Int, permanent: Bool? = nil) {
        self.kind = kind
        self.remainingTurns = remainingTurns
        self.permanent = permanent
    }

    public var isVisible: Bool {
        ["sun", "rain", "sandstorm", "hail"].contains(kind) && (1...8).contains(remainingTurns)
    }

    public var displayName: String {
        switch kind {
        case "sun": return L10n.t("쾌청")
        case "rain": return L10n.t("비")
        case "sandstorm": return L10n.t("모래바람")
        case "hail": return L10n.t("싸라기눈")
        default: return L10n.t("날씨")
        }
    }
}
