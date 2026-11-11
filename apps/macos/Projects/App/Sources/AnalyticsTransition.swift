import Foundation
import PetDomain

/// Derives analytics events from one committed local game transition.
/// `prepare` runs before the save so milestone IDs are stored with it; the caller records the
/// returned events only after that save succeeds.
enum AnalyticsTransition {
    /// Commands that represent a deliberate user action (spec: "의미 있는 행동", 2026-11-11 decision).
    private static let actionKinds: [String: String] = [
        "startBattle": "battle", "strike": "battle", "capture": "battle", "runAway": "battle", "switchGym": "battle",
        "resolveVictory": "battle",
        "purchase": "manage", "rest": "manage", "chooseActive": "manage", "release": "manage",
        "startGym": "gym", "forfeitGym": "gym",
    ]

    static func prepare(previous: TrainerGame, next: inout TrainerGame, command: String?,
                        steps: [LocalBattleStep]) -> [AnalyticsEvent] {
        var events: [AnalyticsEvent] = []
        if previous.pokemon.isEmpty, !next.pokemon.isEmpty { events.append(AnalyticsEvent(name: "starter_selected")) }
        events += growthEvents(previous: previous, next: &next, source: command == nil ? "activity" : "command")
        events += encounterAndBattleEvents(previous: previous, next: &next, command: command, steps: steps)
        if let command, let kind = actionKind(command: command, inBattle: previous.battle != nil) {
            events.append(AnalyticsEvent(name: "meaningful_action",
                                         properties: ["actionKind": .string(kind), "command": .string(command)]))
        }
        return events
    }

    /// Keys of display markers kept in the save until their first display (see `TrainerGame.analyticsMilestones`).
    static let firstUIKey = "firstUI"
    static func levelPrefix(_ pokemonID: UUID) -> String { "level:\(pokemonID):" }
    static func moveKey(pokemonID: UUID, moveID: Int) -> String { "move:\(pokemonID):\(moveID)" }
    static func evolutionPrefix(_ pokemonID: UUID) -> String { "evolution:\(pokemonID):" }
    static func encounterKey(_ id: UUID) -> String { "encounter:\(id)" }

    static func milestoneKind(key: String) -> String? {
        switch key.prefix(while: { $0 != ":" }) {
        case "level": return "levelUp"
        case "move": return "moveLearning"
        case "evolution": return "evolution"
        default: return nil
        }
    }

    static func outcome(command: String?, steps: [LocalBattleStep], capturedWildID: Bool) -> String {
        if steps.contains(where: { $0.defeatStage != nil }) { return "lost" }
        if capturedWildID { return "captured" }
        switch command {
        case "runAway": return "fled"
        case "forfeitGym": return "forfeited"
        default: return "won"
        }
    }

    private static func actionKind(command: String, inBattle: Bool) -> String? {
        // Items are a battle action during a battle and party management outside it.
        if command == "useItem" { return inBattle ? "battle" : "manage" }
        return actionKinds[command]
    }

    private static func growthEvents(previous: TrainerGame, next: inout TrainerGame, source: String) -> [AnalyticsEvent] {
        var levelsGained = 0
        var grownPokemon = 0
        var milestones: [AnalyticsEvent] = []
        for pet in next.pokemon {
            guard let before = previous.pokemon.first(where: { $0.id == pet.id }) else { continue }
            let oldProfile = before.progression.profile, newProfile = pet.progression.profile
            if (newProfile.level, newProfile.experience) > (oldProfile.level, oldProfile.experience) { grownPokemon += 1 }
            if newProfile.level > oldProfile.level {
                levelsGained += newProfile.level - oldProfile.level
                for level in (oldProfile.level + 1)...newProfile.level {
                    milestones += milestone(kind: "levelUp", key: levelPrefix(pet.id) + String(level), in: &next)
                }
            }
            let oldMoves = Set(before.learning?.pending.compactMap(\.moveId) ?? [])
            for moveID in pet.learning?.pending.compactMap(\.moveId) ?? [] where !oldMoves.contains(moveID) {
                milestones += milestone(kind: "moveLearning", key: moveKey(pokemonID: pet.id, moveID: moveID), in: &next)
            }
            if let evolution = pet.progression.pendingEvolution,
               before.progression.pendingEvolution?.targetSpeciesName != evolution.targetSpeciesName {
                milestones += milestone(kind: "evolution", key: evolutionPrefix(pet.id) + evolution.targetSpeciesName, in: &next)
            }
        }
        guard grownPokemon > 0 || !milestones.isEmpty else { return [] }
        let growth = grownPokemon > 0 ? [AnalyticsEvent(name: "growth_applied", properties: [
            "source": .string(source), "levelsGained": .int(levelsGained), "pokemonCount": .int(grownPokemon),
        ])] : []
        return growth + milestones
    }

    private static func milestone(kind: String, key: String, in game: inout TrainerGame) -> [AnalyticsEvent] {
        guard let id = game.registerAnalyticsMilestone(key: key) else { return [] }
        return [AnalyticsEvent(name: "milestone_created",
                               properties: ["kind": .string(kind), "milestoneId": .string(id.uuidString)])]
    }

    private static func encounterAndBattleEvents(previous: TrainerGame, next: inout TrainerGame, command: String?,
                                                 steps: [LocalBattleStep]) -> [AnalyticsEvent] {
        var events: [AnalyticsEvent] = []
        let oldEncounter = previous.pendingEncounter?.analyticsID, newEncounter = next.pendingEncounter?.analyticsID
        if let oldEncounter, oldEncounter != newEncounter {
            // A passed encounter can no longer be opened; drop its marker so it does not crowd out milestones.
            next.consumeAnalyticsMilestone(key: encounterKey(oldEncounter))
        }
        if let id = newEncounter, oldEncounter != id {
            next.registerAnalyticsMilestone(key: encounterKey(id), id: id)
            events.append(AnalyticsEvent(name: "encounter_available", properties: ["encounterId": .string(id.uuidString)]))
        }
        if previous.battle == nil, let battle = next.battle {
            var properties: [String: AnalyticsEvent.Value] = ["battleKind": .string(battle.gym == nil ? "wild" : "gym")]
            if let id = previous.pendingEncounter?.analyticsID { properties["encounterId"] = .string(id.uuidString) }
            events.append(AnalyticsEvent(name: "battle_started", properties: properties))
        }
        if let battle = previous.battle, next.battle == nil {
            let wildID = battle.wild.id
            let captured = next.pokemon.contains { $0.id == wildID } || next.pendingCapturedPokemon?.id == wildID
            let result = outcome(command: command, steps: steps, capturedWildID: captured)
            events.append(AnalyticsEvent(name: "battle_resolved", properties: [
                "battleKind": .string(battle.gym == nil ? "wild" : "gym"), "outcome": .string(result),
            ]))
            if captured { events.append(AnalyticsEvent(name: "capture_completed")) }
        }
        return events
    }
}
