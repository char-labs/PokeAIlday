import Foundation

/// The surface a display happened on. Raw values are sent as analytics properties.
public enum AnalyticsSurface: String, CaseIterable, Sendable {
    case status, party, summary, battle, bag, store, badges, account, evolution
}

/// What the pet view actually put on screen. The app turns first displays into analytics events
/// (metrics spec: a change counts as seen when its view appears, once per change).
public enum AnalyticsDisplay: Hashable, Sendable {
    /// A game panel opened. `byUser` is false when the app opened it for a notice or a battle.
    case panel(AnalyticsSurface, byUser: Bool)
    /// Level and experience of these Pokémon are visible.
    case pokemon([UUID], surface: AnalyticsSurface)
    case moveLearning(pokemonID: UUID, moveID: Int, surface: AnalyticsSurface)
    case evolution(pokemonID: UUID)
    case encounter
    case battleStep(UUID)
    /// A battle phase that should advance on its own stayed visible without advancing (spec: 30 seconds).
    case battleStalled
}
