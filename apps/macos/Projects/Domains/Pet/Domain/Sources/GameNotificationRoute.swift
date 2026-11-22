import Foundation

public struct GameNotificationRoute: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case encounter, evolution, learning, invitation, trade }
    public let id: String
    public let kind: Kind
    public let accountId: UUID
    public let targetId: UUID
    public init(id: String, kind: Kind, accountId: UUID, targetId: UUID) { self.id = id; self.kind = kind; self.accountId = accountId; self.targetId = targetId }
}
