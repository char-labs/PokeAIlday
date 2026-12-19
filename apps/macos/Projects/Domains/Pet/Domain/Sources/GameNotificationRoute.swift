import Foundation

public struct GameNotificationRoute: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case levelUp, encounter, evolution, learning, invitation, trade, gymRematch, linkBattle, hatch }
    public static let nearbyRequestPrefix = "nearby-request-"
    public var isNearbyRequest: Bool { id.hasPrefix(Self.nearbyRequestPrefix) }
    public let id: String
    public let kind: Kind
    public let accountId: UUID
    public let targetId: UUID
    public let badge: GymBadge?
    /// A Johto leader's rematch; older ledgers decode without it.
    public let johtoBadge: JohtoGymBadge?
    public init(id: String, kind: Kind, accountId: UUID, targetId: UUID, badge: GymBadge? = nil, johtoBadge: JohtoGymBadge? = nil) {
        self.id = id
        self.kind = kind
        self.accountId = accountId
        self.targetId = targetId
        self.badge = badge
        self.johtoBadge = johtoBadge
    }
}
