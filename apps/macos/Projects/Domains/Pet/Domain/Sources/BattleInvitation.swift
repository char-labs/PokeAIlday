import Foundation

public struct BattleInvitation: Codable, Equatable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable { case pending = "PENDING", accepted = "ACCEPTED", declined = "DECLINED", cancelled = "CANCELLED", expired = "EXPIRED" }
    public let id: UUID
    public let senderId: UUID
    public let recipientId: UUID
    public let senderName: String
    public let recipientName: String
    public let status: Status
    public let createdAt: Date
    public let expiresAt: Date
    public init(id: UUID, senderId: UUID, recipientId: UUID, senderName: String, recipientName: String, status: Status, createdAt: Date, expiresAt: Date) {
        self.id = id; self.senderId = senderId; self.recipientId = recipientId; self.senderName = senderName; self.recipientName = recipientName
        self.status = status; self.createdAt = createdAt; self.expiresAt = expiresAt
    }
    private enum CodingKeys: String, CodingKey { case id, senderId, recipientId, senderName, recipientName, status, createdAt, expiresAt }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id); senderId = try values.decode(UUID.self, forKey: .senderId)
        recipientId = try values.decode(UUID.self, forKey: .recipientId)
        senderName = try values.decode(String.self, forKey: .senderName); recipientName = try values.decode(String.self, forKey: .recipientName)
        status = try values.decode(Status.self, forKey: .status)
        func date(_ key: CodingKeys) throws -> Date {
            if let value = try? values.decode(Date.self, forKey: key) { return value }
            let raw = try values.decode(String.self, forKey: key)
            let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: raw) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            guard let date = formatter.date(from: raw) else { throw DecodingError.dataCorruptedError(forKey: key, in: values, debugDescription: "Invalid server timestamp") }
            return date
        }
        createdAt = try date(.createdAt); expiresAt = try date(.expiresAt)
    }
    public func isPending(at now: Date = Date()) -> Bool { status == .pending && expiresAt > now }
}
public struct InvitationInbox: Codable, Sendable {
    public let userId: UUID
    public let invitations: [BattleInvitation]
}
