public struct MoveLearningState: Codable, Equatable, Sendable {
    public let catalogVersion: String
    public let level: Int
    public let species: Int
    public let processed: [Int]
    public let pending: [GameMove]
}
