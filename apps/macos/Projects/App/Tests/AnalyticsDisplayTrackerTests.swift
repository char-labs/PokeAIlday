import Foundation
import PetDomain
import PetPresentation
import Testing

struct AnalyticsDisplayTrackerTests {
    private func starter() -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1, tokenBaseline: 0)
        return game
    }

    /// Applies marker items the way the store does after a successful save.
    private func apply(_ items: [AnalyticsDisplayTracker.Item], to game: inout TrainerGame) -> [AnalyticsEvent] {
        items.compactMap { item in
            switch item {
            case let .event(event): return event
            case let .marker(key, event): return game.consumeAnalyticsMilestone(key: key).map(event)
            }
        }
    }

    @Test func growthIsShownOnceAndOnlyAfterItHappens() throws {
        var game = starter()
        var tracker = AnalyticsDisplayTracker(game: game)
        let id = try #require(game.active).id

        #expect(apply(tracker.resolve(.pokemon([id], surface: .party), game: game), to: &game).isEmpty)
        let previous = game
        _ = game.applyTokens(5_000_000)
        _ = AnalyticsTransition.prepare(previous: previous, next: &game, command: nil, steps: [])
        let gained = try #require(game.active).progression.profile.level - previous.active!.progression.profile.level

        let shown = apply(tracker.resolve(.pokemon([id], surface: .party), game: game), to: &game)
        let again = apply(tracker.resolve(.pokemon([id], surface: .summary), game: game), to: &game)

        let feedback = try #require(shown.first { $0.name == "growth_feedback_shown" })
        #expect(feedback.properties["levelsGained"] == .int(gained))
        #expect(shown.filter { $0.name == "milestone_shown" }.count == gained)
        #expect(shown.allSatisfy { $0.name != "milestone_shown" || $0.properties["surface"] == .string("party") })
        #expect(again.isEmpty)
    }

    @Test func moveLearningMatchesOnlyItsOwnMove() throws {
        var game = starter()
        let id = try #require(game.active).id
        game.registerAnalyticsMilestone(key: AnalyticsTransition.moveKey(pokemonID: id, moveID: 123))
        var tracker = AnalyticsDisplayTracker(game: game)

        let other = apply(tracker.resolve(.moveLearning(pokemonID: id, moveID: 12, surface: .party), game: game), to: &game)
        let own = apply(tracker.resolve(.moveLearning(pokemonID: id, moveID: 123, surface: .battle), game: game), to: &game)

        #expect(other.isEmpty)
        #expect(own.map(\.name) == ["milestone_shown"])
        #expect(own.first?.properties["kind"] == .string("moveLearning"))
    }

    @Test func battleResultIsShownOnceForItsLastStep() {
        var game = starter()
        var tracker = AnalyticsDisplayTracker(game: game)
        let last = UUID()
        tracker.expectBattleResult(stepID: last, properties: ["outcome": .string("won")])

        let early = apply(tracker.resolve(.battleStep(UUID()), game: game), to: &game)
        let shown = apply(tracker.resolve(.battleStep(last), game: game), to: &game)
        let again = apply(tracker.resolve(.battleStep(last), game: game), to: &game)

        #expect(early.isEmpty)
        #expect(shown.map(\.name) == ["battle_result_shown"])
        #expect(again.isEmpty)
    }

    @Test func stalledBattleIsRecordedAsTimeout() {
        var game = starter()
        var tracker = AnalyticsDisplayTracker(game: game)

        let events = apply(tracker.resolve(.battleStalled(.recall, panel: .covered), game: game), to: &game)

        #expect(events.map(\.name) == ["battle_blocked"])
        #expect(events.first?.properties["reason"] == .string("timeout"))
        #expect(events.first?.properties["battlePhase"] == .string("recall"))
        #expect(events.first?.properties["panelVisibility"] == .string("covered"))
    }

    @Test func panelOpenIsMeaningfulOnlyWhenTheUserOpensAGrowthPanel() {
        var game = TrainerGame()
        var tracker = AnalyticsDisplayTracker(game: game)

        let automatic = apply(tracker.resolve(.panel(.status, byUser: false), game: game), to: &game)
        let shop = apply(tracker.resolve(.panel(.store, byUser: true), game: game), to: &game)
        let party = apply(tracker.resolve(.panel(.party, byUser: true), game: game), to: &game)

        #expect(automatic.isEmpty)
        #expect(shop.isEmpty)
        #expect(party.map(\.name) == ["meaningful_action"])
    }
}
