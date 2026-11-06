import Foundation

public struct WildEncounter: Codable, Equatable, Sendable {
    public var pokemon: GamePokemon
    public let createdAt: Date
}
