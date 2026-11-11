import Foundation

/// Analytics identity stored with the local save; it is not a game or account identifier.
public struct AnalyticsProfile: Codable, Equatable, Sendable {
    public enum Origin: String, Codable, Sendable {
        /// Assigned before the first starter, so the profile begins with a new adventure.
        case newAdventure
        /// Assigned to a save that already had Pokémon when analytics was introduced.
        case existingSave
    }

    public let id: UUID
    public let origin: Origin

    public init(id: UUID, origin: Origin) {
        self.id = id
        self.origin = origin
    }
}
