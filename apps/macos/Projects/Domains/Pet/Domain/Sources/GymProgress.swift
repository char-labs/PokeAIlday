import Foundation

/// Server-issued progression. Legacy display badges do not unlock server content.
public struct GymProgress: Codable, Equatable, Sendable {
    public let rulesVersion: String
    public let clearedBadges: [String]

    public init(rulesVersion: String = "kanto-gym-v1", clearedBadges: [String] = []) {
        self.rulesVersion = rulesVersion
        self.clearedBadges = clearedBadges
    }

    public var verifiedTier: Int {
        let order = GymBadge.allCases.map(\.rawValue)
        guard rulesVersion == "kanto-gym-v1", clearedBadges.count <= order.count,
              clearedBadges == Array(order.prefix(clearedBadges.count)) else { return 0 }
        return clearedBadges.count
    }
}
