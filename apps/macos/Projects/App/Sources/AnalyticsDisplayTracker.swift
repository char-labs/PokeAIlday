import Foundation
import PetDomain
import PetPresentation

/// Turns what the pet view reports as displayed into analytics events (metrics spec 4순위).
/// Changes that must count once across launches use markers kept in the save; the caller consumes
/// a marker with a save and records its event only after that save succeeds.
struct AnalyticsDisplayTracker {
    enum Item {
        case event(AnalyticsEvent)
        /// Recorded only when the marker is still in the save; built from the marker's stored ID.
        case marker(key: String, event: (UUID) -> AnalyticsEvent)
    }

    private struct Growth: Comparable {
        let level: Int, experience: Int
        static func < (lhs: Growth, rhs: Growth) -> Bool { (lhs.level, lhs.experience) < (rhs.level, rhs.experience) }
    }

    private static let panelActions: Set<AnalyticsSurface> = [.status, .party, .summary]
    /// Growth already on screen, so a later display reports only what changed since then.
    private var shownGrowth: [UUID: Growth]
    private var pendingResult: (stepID: UUID, properties: [String: AnalyticsEvent.Value])?

    init(game: TrainerGame) {
        shownGrowth = Dictionary(uniqueKeysWithValues: game.pokemon.map { ($0.id, Self.growth($0)) })
    }

    /// The result of a resolved battle counts as shown when its last step appears.
    mutating func expectBattleResult(stepID: UUID, properties: [String: AnalyticsEvent.Value]) {
        pendingResult = (stepID, properties)
    }

    mutating func resolve(_ display: AnalyticsDisplay, game: TrainerGame) -> [Item] {
        switch display {
        case let .panel(surface, byUser):
            var items = [Item.marker(key: AnalyticsTransition.firstUIKey) { _ in
                AnalyticsEvent(name: "app_first_ui_opened", properties: ["surface": .string(surface.rawValue)])
            }]
            if byUser, Self.panelActions.contains(surface) {
                items.append(.event(AnalyticsEvent(name: "meaningful_action",
                    properties: ["actionKind": .string("panel"), "panel": .string(surface.rawValue)])))
            }
            return items
        case let .pokemon(ids, surface):
            return growthItems(ids: ids, surface: surface, game: game)
                + ids.flatMap { id in milestoneItems(surface: surface, game: game) { $0.hasPrefix(AnalyticsTransition.levelPrefix(id)) } }
        case let .moveLearning(pokemonID, moveID, surface):
            let key = AnalyticsTransition.moveKey(pokemonID: pokemonID, moveID: moveID)
            return milestoneItems(surface: surface, game: game) { $0 == key }
        case let .evolution(pokemonID):
            return milestoneItems(surface: .evolution, game: game) { $0.hasPrefix(AnalyticsTransition.evolutionPrefix(pokemonID)) }
        case .encounter:
            guard let id = game.pendingEncounter?.analyticsID else { return [] }
            return [.marker(key: AnalyticsTransition.encounterKey(id)) { id in
                AnalyticsEvent(name: "encounter_opened", properties: ["encounterId": .string(id.uuidString)])
            }]
        case let .battleStalled(phase, panel):
            return [.event(AnalyticsEvent(name: "battle_blocked", properties: [
                "reason": .string("timeout"), "battlePhase": .string(phase.rawValue), "panelVisibility": .string(panel.rawValue),
            ]))]
        case let .battleStep(id):
            guard let pending = pendingResult, pending.stepID == id else { return [] }
            pendingResult = nil
            return [.event(AnalyticsEvent(name: "battle_result_shown", properties: pending.properties))]
        }
    }

    private mutating func growthItems(ids: [UUID], surface: AnalyticsSurface, game: TrainerGame) -> [Item] {
        var levelsGained = 0, grownPokemon = 0
        for id in ids {
            guard let pet = game.pokemon.first(where: { $0.id == id }) else { continue }
            let current = Self.growth(pet)
            defer { shownGrowth[id] = current }
            // The first sighting of a newly owned Pokémon only sets its baseline.
            guard let shown = shownGrowth[id], shown < current else { continue }
            grownPokemon += 1
            levelsGained += current.level - shown.level
        }
        guard grownPokemon > 0 else { return [] }
        return [.event(AnalyticsEvent(name: "growth_feedback_shown", properties: [
            "surface": .string(surface.rawValue), "levelsGained": .int(levelsGained), "pokemonCount": .int(grownPokemon),
        ]))]
    }

    private func milestoneItems(surface: AnalyticsSurface, game: TrainerGame, matching: (String) -> Bool) -> [Item] {
        game.analyticsMilestones.filter { matching($0.key) }.compactMap { milestone in
            guard let kind = AnalyticsTransition.milestoneKind(key: milestone.key) else { return nil }
            return .marker(key: milestone.key) { id in
                AnalyticsEvent(name: "milestone_shown", properties: [
                    "kind": .string(kind), "milestoneId": .string(id.uuidString), "surface": .string(surface.rawValue),
                ])
            }
        }
    }

    private static func growth(_ pet: GamePokemon) -> Growth {
        let profile = pet.progression.profile
        return Growth(level: profile.level, experience: profile.experience)
    }
}
