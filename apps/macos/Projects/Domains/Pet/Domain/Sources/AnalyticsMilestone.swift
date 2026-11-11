import Foundation

/// Links a growth milestone's creation and first display for analytics. The key is built from
/// local game identifiers and never leaves the device; only `id` is sent.
public struct AnalyticsMilestone: Codable, Equatable, Sendable {
    public let key: String
    public let id: UUID

    public init(key: String, id: UUID) {
        self.key = key
        self.id = id
    }
}
