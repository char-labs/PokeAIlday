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

    @Test func firstStarterIsRecordedOnce() throws {
        let empty = TrainerGame()
        var next = empty
        next.chooseLocalStarter("Bulbasaur", seed: 1, tokenBaseline: 0)

        let events = AnalyticsTransition.prepare(previous: empty, next: &next, command: nil, steps: [])

        #expect(names(events) == ["starter_selected"])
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
        let levelMilestones = events.filter { $0.name == "milestone_created" && $0.properties["kind"] == .string("levelUp") }
        #expect(levelMilestones.count == gained)
        #expect(!events.contains { $0.name == "meaningful_action" })
        // Each milestone ID is kept in the save so its first display can be linked later.
        let id = try #require(next.active).id
        let level = try #require(next.active).progression.profile.level
        let stored = try #require(next.analyticsMilestoneID(key: "level:\(id):\(level)"))
        #expect(levelMilestones.contains { $0.properties["milestoneId"] == .string(stored.uuidString) })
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
        next.performLocalCommand("purchase", item: InventoryItem.potion.rawValue)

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
