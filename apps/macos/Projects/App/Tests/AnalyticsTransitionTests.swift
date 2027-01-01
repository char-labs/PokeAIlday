import Foundation
import PetDomain
import Testing

struct AnalyticsTransitionTests {
    private func starter() -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1, tokenBaseline: 0)
        return game
    }

    private func names(_ events: [AnalyticsEvent]) -> [String] { events.map(\.name) }

    @Test func kantoBadgeChallengeAndDeflectedBall() throws {
        let initial = starter()
        var next = initial
        next.performLocalCommand(.startGym(.boulder)) { _ in }
        let started = AnalyticsTransition.prepare(previous: initial, next: &next, command: "startGym", steps: [])
        #expect(started.first { $0.name == "battle_started" }?.properties["kantoRematch"] == .bool(false))
        var rematch = try #require(next.battle)
        rematch.gym = GymChallenge(gymId: GymBadge.boulder.rawValue, rulesVersion: GymRematch.rulesVersion,
                                   remainingOpponents: [], opponentCount: 1)
        #expect(AnalyticsTransition.battleProperties(rematch, game: next)["kantoRematch"] == .bool(true))
        let inGym = next
        var steps: [LocalBattleStep] = []
        next.performLocalCommand(.capture(ball: .pokeBall)) { steps.append($0) }
        #expect(steps.contains { $0.capture?.deflected == true })
        let rejected = AnalyticsTransition.prepare(previous: inGym, next: &next, command: "capture", steps: steps)
        #expect(rejected.first { $0.name == "meaningful_action" }?.properties["captureSucceeded"] == nil)
        next = inGym
        next.performLocalCommand(.forfeitGym) { _ in }
        let ended = AnalyticsTransition.prepare(previous: inGym, next: &next, command: "forfeitGym", steps: [])
        #expect(ended.first { $0.name == "battle_resolved" }?.properties["kantoRematch"] == .bool(false))
    }

    @Test func missedCaptureIsAnAttemptButAnUnprocessedCommandIsNot() throws {
        var before = starter()
        _ = before.applyTokens(5_000_000)
        before.startBattle()
        let battle = try #require(before.battle)
        let missed = CapturePolicy.resolve(currentHP: 100, maxHP: 100, baseCatchRate: 1, ball: .pokeBall, seed: "miss")
        try #require(!missed.success)
        let step = LocalBattleStep(player: try #require(before.active), opponent: battle.wild, message: "",
                                   capture: .init(ball: .pokeBall, result: missed, initialPartyCount: 1))
        var next = before
        let events = AnalyticsTransition.prepare(previous: before, next: &next, command: "capture", steps: [step])
        #expect(events.first { $0.name == "meaningful_action" }?.properties["captureSucceeded"] == .bool(false))
        let skipped = AnalyticsTransition.prepare(previous: before, next: &next, command: "capture", steps: [])
        #expect(skipped.first { $0.name == "meaningful_action" }?.properties["captureSucceeded"] == nil)
    }

    @Test func firstStarterIsRecordedOnce() throws {
        let empty = TrainerGame()
        var next = empty
        next.chooseLocalStarter("Bulbasaur", seed: 1, tokenBaseline: 0)

        let events = AnalyticsTransition.prepare(previous: empty, next: &next, command: nil, steps: [])

        #expect(names(events) == ["starter_selected"])
        #expect(events.first?.properties == ["speciesId": .int(1), "startingLevel": .int(5)])
        let saved = next
        #expect(!names(AnalyticsTransition.prepare(previous: saved, next: &next, command: nil, steps: [])).contains("starter_selected"))
    }

    /// Briefcase spec acceptance 1: a Johto starter is recorded with its own species ID.
    @Test(arguments: [("Chikorita", 152), ("Cyndaquil", 155), ("Totodile", 158)])
    func johtoStartersAreRecordedWithTheirSpecies(species: String, dex: Int) {
        let empty = TrainerGame()
        var next = empty
        next.chooseLocalStarter(species, seed: 1, tokenBaseline: 0, johto: true)
        let events = AnalyticsTransition.prepare(previous: empty, next: &next, command: nil, steps: [])
        #expect(events.first { $0.name == "starter_selected" }?.properties["speciesId"] == .int(dex))
    }

    @Test func activityGrowthRecordsGrowthAndOneMilestonePerLevel() throws {
        let previous = starter()
        var next = previous
        _ = next.applyTokens(5_000_000)
        let gained = try #require(next.active).progression.profile.level - previous.active!.progression.profile.level
        #expect(gained >= 2)

        let events = AnalyticsTransition.prepare(previous: previous, next: &next, command: nil, steps: [])

        let growth = try #require(events.first { $0.name == "growth_applied" })
        #expect(growth.properties["source"] == .string("activity"))
        #expect(growth.properties["levelsGained"] == .int(gained))
        let starterGrowth = try #require(events.first { $0.name == "starter_level_up" })
        #expect(starterGrowth.properties == [
            "fromLevel": .int(5), "toLevel": .int(5 + gained), "growthSource": .string("token"),
        ])
        let encounter = try #require(events.first { $0.name == "encounter_available" })
        #expect(encounter.properties["desktopContribution"] == .string("token_only"))
        #expect(encounter.properties["encounterRulesVersion"] == .string("local-v1"))
        let levelMilestones = events.filter { $0.name == "milestone_created" && $0.properties["kind"] == .string("levelUp") }
        #expect(levelMilestones.count == gained)
        #expect(!events.contains { $0.name == "meaningful_action" })
        // Each milestone ID is kept in the save so its first display can be linked later.
        let id = try #require(next.active).id
        let level = try #require(next.active).progression.profile.level
        let stored = try #require(next.analyticsMilestoneID(key: "level:\(id):\(level)"))
        #expect(levelMilestones.contains { $0.properties["milestoneId"] == .string(stored.uuidString) })
    }

    @Test func mixedEncounterAttributionSurvivesSaveAndResetsAfterSpawn() throws {
        var game = starter()
        _ = game.applyTokens(15_000)  // half of the 30,000-token gauge
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        for _ in 0..<4 { game.applyDesktopEncounterActivity(seconds: 30) }
        var next = game
        next.applyDesktopEncounterActivity(seconds: 30)
        let events = AnalyticsTransition.prepare(previous: game, next: &next, command: nil, steps: [])
        let encounter = try #require(events.first { $0.name == "encounter_available" })
        #expect(encounter.properties["desktopContribution"] == .string("mixed"))

        let resolvedAt = Date()
        next.runAway(now: resolvedAt)
        game = next
        for _ in 0..<10 { next.applyDesktopEncounterActivity(seconds: 30, now: resolvedAt.addingTimeInterval(180)) }
        let nextEvents = AnalyticsTransition.prepare(previous: game, next: &next, command: nil, steps: [])
        #expect(nextEvents.first { $0.name == "encounter_available" }?.properties["desktopContribution"] == .string("desktop_only"))
    }

    /// A shiny wild Pokémon records when it appears and when it is caught; a regular one records neither.
    @Test func shinyEncounterAndCaptureAreRecorded() throws {
        var previous = starter()
        var next = previous
        _ = next.applyTokens(5_000_000)
        let regular = AnalyticsTransition.prepare(previous: previous, next: &next, command: nil, steps: [])
        #expect(regular.contains { $0.name == "encounter_available" })
        #expect(!regular.contains { $0.name.hasPrefix("shiny_") })

        next = previous
        _ = next.applyTokens(5_000_000)
        var save = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(next)) as? [String: Any])
        var encounter = try #require(save["pendingEncounter"] as? [String: Any])
        var wild = try #require(encounter["pokemon"] as? [String: Any])
        wild["shiny"] = true
        encounter["pokemon"] = wild
        save["pendingEncounter"] = encounter
        var inventory = try #require(save["inventory"] as? [String: Any])
        inventory["stacks"] = ((inventory["stacks"] as? [Any]) ?? []) + ["masterBall", 1]
        save["inventory"] = inventory
        next = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: save))
        let appeared = AnalyticsTransition.prepare(previous: previous, next: &next, command: nil, steps: [])
        let pending = try #require(next.pendingEncounter)
        let dex = try #require(KantoSpecies.species(named: pending.pokemon.name)?.dexNumber)
        let shiny = try #require(appeared.first { $0.name == "shiny_encounter_available" })
        #expect(shiny.properties == ["speciesId": .int(dex), "encounterId": .string(try #require(pending.analyticsID).uuidString)])

        let offer = next
        next.startBattle()
        let started = AnalyticsTransition.prepare(previous: offer, next: &next, command: "startBattle", steps: [])
        let start = try #require(started.first { $0.name == "battle_started" })
        let id = AnalyticsEvent.Value.string(start.eventID.uuidString)
        #expect(start.properties["battleAttemptId"] == id)
        #expect(start.properties["alreadyCaught"] == .bool(false))
        #expect(start.properties["kantoBadgeCount"] == .int(0))
        next = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(next))
        previous = next
        var steps: [LocalBattleStep] = []
        next.performLocalCommand(.capture(ball: .masterBall)) { steps.append($0) }
        let caught = AnalyticsTransition.prepare(previous: previous, next: &next, command: "capture", steps: steps)
        #expect(caught.contains { $0.name == "capture_completed" })
        #expect(caught.first { $0.name == "battle_resolved" }?.properties["battleAttemptId"] == id)
        #expect(caught.first { $0.name == "meaningful_action" }?.properties["battleAttemptId"] == id)
        #expect(caught.first { $0.name == "meaningful_action" }?.properties["alreadyCaught"] == .bool(false))
        #expect(next.analyticsMilestoneID(key: AnalyticsTransition.battleKey) == nil)
        #expect(caught.first { $0.name == "meaningful_action" }?.properties["captureSucceeded"] == .bool(true))
        #expect(caught.first { $0.name == "battle_resolved" }?.properties["kantoRematch"] == nil)
        #expect(caught.first { $0.name == "shiny_capture_completed" }?.properties == ["speciesId": .int(dex)])
    }

    @Test func legacySaveDoesNotGuessStarterOrEncounterAttribution() throws {
        var game = starter()
        _ = game.applyTokens(20_000)
        var save = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        save.removeValue(forKey: "starterPokemonID")
        save.removeValue(forKey: "encounterDesktopUnits")
        let previous = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: save))
        var next = previous
        _ = next.applyTokens(5_000_000)
        let events = AnalyticsTransition.prepare(previous: previous, next: &next, command: nil, steps: [])

        #expect(events.contains { $0.name == "growth_applied" })
        #expect(!events.contains { $0.name == "starter_level_up" || $0.name == "starter_selected" })
        #expect(events.first { $0.name == "encounter_available" }?.properties["desktopContribution"] == .string("unknown"))
    }

    @Test func restoredStarterRemainsTrackedAfterEvolution() throws {
        var game = starter()
        _ = game.applyTokens(5_000_000)
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        var next = restored
        next.acceptEvolution()
        #expect(next.active?.name == "Ivysaur")
        let evolved = next
        _ = next.applyTokens(50_000_000)
        let events = AnalyticsTransition.prepare(previous: evolved, next: &next, command: nil, steps: [])
        #expect(events.first { $0.name == "starter_level_up" }?.properties["growthSource"] == .string("token"))
        #expect(!names(events).contains("starter_selected"))
    }

    @Test func battleRewardTracksStarterEvenWhenItIsNotTheLead() throws {
        let game = starter()
        var first = try #require(game.active)
        first.progression = PetProgression(profile: PetProfile(speciesName: "Bulbasaur", level: 5, experience: 599))
        var anotherGame = TrainerGame()
        anotherGame.chooseLocalStarter("Squirtle", seed: 1)
        var lead = try #require(anotherGame.active)
        lead.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        var opponent = GamePokemon(species: "Pidgey", level: 5)
        opponent.hp = 1
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1
        battle.experienceParticipantIDs = [lead.id, first.id]
        var save = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        save["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([lead, first]))
        save["activeID"] = lead.id.uuidString
        save["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        let previous = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: save))
        var next = previous
        var steps: [LocalBattleStep] = []
        next.performLocalCommand(.strike(slot: 0)) { steps.append($0) }

        let events = AnalyticsTransition.prepare(previous: previous, next: &next, command: "strike", steps: steps)
        let starterGrowth = try #require(events.first { $0.name == "starter_level_up" })
        #expect(starterGrowth.properties == [
            "fromLevel": .int(5), "toLevel": .int(6), "growthSource": .string("battle"),
        ])
    }

    @Test func unchangedMilestonesAreNotRecordedAgain() throws {
        let previous = starter()
        var grown = previous
        _ = grown.applyTokens(5_000_000)
        _ = AnalyticsTransition.prepare(previous: previous, next: &grown, command: nil, steps: [])
        var next = grown
        next.chooseActive(try #require(grown.active).id)

        let events = AnalyticsTransition.prepare(previous: grown, next: &next, command: "chooseActive", steps: [])

        #expect(!events.contains { $0.name == "milestone_created" || $0.name == "growth_applied" })
    }

    @Test func userCommandsMapToMeaningfulActionKinds() throws {
        let previous = starter()
        var next = previous
        next.performLocalCommand(.purchase(.potion, quantity: 1))

        let events = AnalyticsTransition.prepare(previous: previous, next: &next, command: "purchase", steps: [])

        let action = try #require(events.first { $0.name == "meaningful_action" })
        #expect(action.properties["actionKind"] == .string("manage"))
        #expect(action.properties["command"] == .string("purchase"))
    }

    @Test func automaticCommandsAreNotMeaningfulActions() throws {
        let previous = starter()
        var next = previous
        _ = next.applyTokens(5_000_000)

        let events = AnalyticsTransition.prepare(previous: previous, next: &next, command: "refreshLearning", steps: [])

        #expect(!events.contains { $0.name == "meaningful_action" })
    }

    @Test func battleOutcomeComesFromTheCommandAndSteps() throws {
        #expect(AnalyticsTransition.outcome(command: "runAway", steps: [], capturedWildID: false) == "fled")
        #expect(AnalyticsTransition.outcome(command: "forfeitGym", steps: [], capturedWildID: false) == "forfeited")
        #expect(AnalyticsTransition.outcome(command: "capture", steps: [], capturedWildID: true) == "captured")
        #expect(AnalyticsTransition.outcome(command: "strike", steps: [], capturedWildID: false) == "won")
        let pet = GamePokemon(species: "Bulbasaur", level: 5)
        let blackout = LocalBattleStep(player: pet, opponent: pet, message: "", defeatStage: .blackout)
        #expect(AnalyticsTransition.outcome(command: "strike", steps: [blackout], capturedWildID: false) == "lost")
    }
}
