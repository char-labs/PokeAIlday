import Foundation

/// Server-owned field state. Unknown future kinds remain decodable without inventing an effect.
public struct BattleWeatherState: Codable, Equatable, Sendable {
    public let kind: String
    public let remainingTurns: Int

    public init(kind: String, remainingTurns: Int) {
        self.kind = kind
        self.remainingTurns = remainingTurns
    }

    public var isVisible: Bool {
        ["sun", "rain", "sandstorm", "hail"].contains(kind) && (1...5).contains(remainingTurns)
    }

    public var displayName: String {
        switch kind {
        case "sun": return "쾌청"
        case "rain": return "비"
        case "sandstorm": return "모래바람"
        case "hail": return "싸라기눈"
        default: return "날씨"
        }
    }
}
