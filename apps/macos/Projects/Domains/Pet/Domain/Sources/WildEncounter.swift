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

    public var pokemon: GamePokemon
    public let createdAt: Date
    /// Analytics-only correlation ID; the game never reads it.
    public var analyticsID: UUID? = nil
    public internal(set) var analyticsDesktopContribution: DesktopContribution? = nil
}
