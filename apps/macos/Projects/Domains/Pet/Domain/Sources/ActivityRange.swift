import Foundation

public struct ActivityRange: Codable, Equatable, Sendable {
    public let eventId: UUID
    public let sourceKey: String
    public let startCredit: Int64
    public let endCredit: Int64

    public init(eventId: UUID = UUID(), sourceKey: String, startCredit: Int64, endCredit: Int64) {
        self.eventId = eventId
        self.sourceKey = sourceKey
        self.startCredit = startCredit
        self.endCredit = endCredit
    }
}
