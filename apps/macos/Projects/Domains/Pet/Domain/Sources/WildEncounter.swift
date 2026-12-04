import Foundation

public struct WildEncounter: Codable, Equatable, Sendable {
    public enum DesktopContribution: String, Codable, Sendable {
        case tokenOnly = "token_only"
        case mostlyToken = "mostly_token"
        case mixed
        case mostlyDesktop = "mostly_desktop"
        case desktopOnly = "desktop_only"
        case unknown
    }

    /// A gauge trainer waiting to battle (spec 2026-12-04-local-trainer-battles); `pokemon` is their first Pokémon.
    public struct Trainer: Codable, Equatable, Sendable {
        public let classID: String
        public let remainingOpponents: [GamePokemon]

        public var trainerClass: LocalTrainerClass? { LocalTrainerClass.all.first { $0.id == classID } }
    }

    public var pokemon: GamePokemon
    public let createdAt: Date
    /// Analytics-only correlation ID; the game never reads it.
    public var analyticsID: UUID? = nil
    public internal(set) var analyticsDesktopContribution: DesktopContribution? = nil
    /// Nil for a wild Pokémon and in saves from before trainer battles.
    public internal(set) var trainer: Trainer? = nil
}
