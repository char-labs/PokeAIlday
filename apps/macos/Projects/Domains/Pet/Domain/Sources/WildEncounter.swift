import Foundation

public struct WildEncounter: Codable, Equatable, Sendable {
    public var pokemon: GamePokemon
    public let createdAt: Date
    /// Analytics-only correlation ID; the game never reads it.
    public var analyticsID: UUID? = nil
}
