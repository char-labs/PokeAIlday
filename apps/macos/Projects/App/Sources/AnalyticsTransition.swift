import Foundation
import PetDomain

/// Derives analytics events from one committed local game transition.
/// `prepare` runs before the save so milestone IDs are stored with it; the caller records the
/// returned events only after that save succeeds.
enum AnalyticsTransition {
    /// `wild`, `gym` (Gym Leaders, Green and Red) or `trainer` (encounter-gauge trainers, spec 2026-12-04-local-trainer-battles).
    static func battleKind(_ battle: BattleState) -> String {
        guard let gym = battle.gym else { return "wild" }
        return LocalTrainerClass.with(gymID: gym.gymId) == nil ? "gym" : "trainer"
    }

    static let battleKey = "battleAttempt"

    static func battleProperties(_ battle: BattleState, game: TrainerGame) -> [String: AnalyticsEvent.Value] {
        var properties: [String: AnalyticsEvent.Value] = ["battleKind": .string(battleKind(battle))]
        properties["kantoBadgeCount"] = .int(game.gymBadgeTier)
        if let id = game.analyticsMilestoneID(key: battleKey) {
            properties["battleAttemptId"] = .string(id.uuidString)
        }
        if battle.gym == nil, let dex = battle.wild.serverStats?.dexNumber {
            properties["alreadyCaught"] = .bool(game.caughtSpecies.contains(dex))
        }
        if let gym = battle.gym, gym.badge != nil {
            properties["kantoRematch"] = .bool(gym.isRematch)
        }
        return properties
    }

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
        if previous.starterPokemonID == nil, let starter = next.pokemon.first,
           next.starterPokemonID == starter.id, let speciesID = starter.serverStats?.dexNumber {
            events.append(AnalyticsEvent(name: "starter_selected",
                properties: ["speciesId": .int(speciesID), "startingLevel": .int(starter.progression.profile.level)]))
        }
        events += growthEvents(previous: previous, next: &next, command: command, steps: steps)
        events += encounterAndBattleEvents(previous: previous, next: &next, command: command, steps: steps)
        if let command, let kind = actionKind(command: command, inBattle: previous.battle != nil) {
            var properties: [String: AnalyticsEvent.Value] = ["actionKind": .string(kind), "command": .string(command)]
            if command == "capture", let attempt = steps.lazy.compactMap({ $0.capture }).first, !attempt.deflected {
                if let battle = previous.battle {
                    properties.merge(battleProperties(battle, game: previous)) { current, _ in current }
                }
                properties["captureSucceeded"] = .bool(attempt.result.success)
            }
            events.append(AnalyticsEvent(name: "meaningful_action", properties: properties))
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

    private static func growthEvents(previous: TrainerGame, next: inout TrainerGame, command: String?,
                                     steps: [LocalBattleStep]) -> [AnalyticsEvent] {
        var levelsGained = 0
        var grownPokemon = 0
        var milestones: [AnalyticsEvent] = []
        var starterGrowth: [AnalyticsEvent] = []
        for pet in next.pokemon {
            guard let before = previous.pokemon.first(where: { $0.id == pet.id }) else { continue }
            let oldProfile = before.progression.profile, newProfile = pet.progression.profile
            if (newProfile.level, newProfile.experience) > (oldProfile.level, oldProfile.experience) { grownPokemon += 1 }
            if newProfile.level > oldProfile.level {
                levelsGained += newProfile.level - oldProfile.level
                if pet.id == next.starterPokemonID {
                    let source: String
                    if command == nil, next.processedTokens > previous.processedTokens {
                        source = "token"
                    } else if steps.contains(where: { $0.experienceAward?.pokemonID == pet.id }) {
                        source = "battle"
                    } else {
                        source = "other"
                    }
                    starterGrowth.append(AnalyticsEvent(name: "starter_level_up", properties: [
                        "fromLevel": .int(oldProfile.level), "toLevel": .int(newProfile.level), "growthSource": .string(source),
                    ]))
                }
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
            "source": .string(command == nil ? "activity" : "command"),
            "levelsGained": .int(levelsGained), "pokemonCount": .int(grownPokemon),
        ])] : []
        return growth + milestones + starterGrowth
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
            var properties: [String: AnalyticsEvent.Value] = ["encounterId": .string(id.uuidString)]
            if let contribution = next.pendingEncounter?.analyticsDesktopContribution {
                properties["desktopContribution"] = .string(contribution.rawValue)
                properties["encounterRulesVersion"] = .string(TrainerGame.localEncounterAnalyticsRulesVersion)
            }
            events.append(AnalyticsEvent(name: "encounter_available", properties: properties))
            if let wild = next.pendingEncounter?.pokemon, wild.isShiny {
                events.append(shinyEvent("shiny_encounter_available", wild, encounterID: id))
            }
        }
        if previous.battle == nil, let battle = next.battle {
            let id = UUID()
            next.consumeAnalyticsMilestone(key: battleKey)
            next.registerAnalyticsMilestone(key: battleKey, id: id)
            var properties = battleProperties(battle, game: next)
            if let id = previous.pendingEncounter?.analyticsID { properties["encounterId"] = .string(id.uuidString) }
            events.append(AnalyticsEvent(name: "battle_started", properties: properties, eventID: id))
        }
        if let battle = previous.battle, next.battle == nil {
            let wildID = battle.wild.id
            let captured = next.pokemon.contains { $0.id == wildID } || next.pendingCapturedPokemon?.id == wildID
            let result = outcome(command: command, steps: steps, capturedWildID: captured)
            var properties = battleProperties(battle, game: previous)
            next.consumeAnalyticsMilestone(key: battleKey)
            properties["outcome"] = .string(result)
            events.append(AnalyticsEvent(name: "battle_resolved", properties: properties))
            if captured { events.append(AnalyticsEvent(name: "capture_completed")) }
            if captured, battle.wild.isShiny { events.append(shinyEvent("shiny_capture_completed", battle.wild, encounterID: nil)) }
        }
        return events
    }

    /// Shiny Pokémon are rare (spec 2026-12-03-shiny-analytics): the species only, no nickname or game IDs.
    private static func shinyEvent(_ name: String, _ pokemon: GamePokemon, encounterID: UUID?) -> AnalyticsEvent {
        var properties: [String: AnalyticsEvent.Value] = [:]
        if let dex = KantoSpecies.species(named: pokemon.name)?.dexNumber { properties["speciesId"] = .int(dex) }
        if let encounterID { properties["encounterId"] = .string(encounterID.uuidString) }
        return AnalyticsEvent(name: name, properties: properties)
    }
}
