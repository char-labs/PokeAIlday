import Foundation

public struct ActivityBatch: Codable, Equatable, Sendable {
    public let batchId: UUID
    public let epochId: String?
    public let activities: [ActivityRange]

    public init(batchId: UUID = UUID(), epochId: String?, activities: [ActivityRange]) {
        self.batchId = batchId
        self.epochId = epochId
        self.activities = activities
    }
}
