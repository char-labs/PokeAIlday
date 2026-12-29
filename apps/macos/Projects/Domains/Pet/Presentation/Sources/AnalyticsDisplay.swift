import Foundation
import PetDomain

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
    case battleStalled(AnalyticsBattlePhase, panel: AnalyticsPanelVisibility)
}

/// The battle animation that was playing. Raw values are sent as analytics properties.
public enum AnalyticsBattlePhase: String, CaseIterable, Sendable {
    case entrance, trainer, weather, confusion, residual, battleExit, defeat, recall, sendOut, forcedExit
    case capture, faint, statChange, experience, move
    /// A server battle's playback, which has no local step.
    case remote

    /// Follows the order `PetView.playLocalDamageStep` picks its timeline in.
    init(step: LocalBattleStep) {
        if !step.hitSteps.isEmpty { self = .move }
        else if step.trainerAppearance?.slidesIn == true || step.trainerAppearance == .leaving { self = .trainer }
        else if let weather = step.weather, weather.phase != .ends { self = .weather }
        else if step.confusion != nil { self = .confusion }
        else if step.residual != nil { self = .residual }
        else if step.fadesBattleOut { self = .battleExit }
        else if step.defeatStage != nil { self = .defeat }
        else if let transition = step.pokemonTransition {
            switch transition.kind {
            case .recall: self = .recall
            case .sendOut: self = .sendOut
            case .forcedExit: self = .forcedExit
            }
        }
        else if step.capture != nil { self = .capture }
        else if step.faintedSideIsPlayer != nil { self = .faint }
        else if let change = step.statChange, change.amount != 0 { self = .statChange }
        else if step.experienceAward != nil { self = .experience }
        else { self = .move }
    }
}

/// Whether the game panel could be seen. macOS also counts a panel as covered while the display is off or locked.
public enum AnalyticsPanelVisibility: String, CaseIterable, Sendable {
    case visible, covered, closed

    init(isOpen: Bool, isUncovered: Bool) {
        self = !isOpen ? .closed : isUncovered ? .visible : .covered
    }
}
