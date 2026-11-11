import Foundation
import Testing
@testable import PetDomain

struct AnalyticsMilestoneTests {
    @Test func registeringTheSameKeyTwiceKeepsTheFirstID() throws {
        var game = TrainerGame()

        let first = game.registerAnalyticsMilestone(key: "level:a:6")
        let again = game.registerAnalyticsMilestone(key: "level:a:6")

        #expect(first != nil)
        #expect(again == nil)
        #expect(game.analyticsMilestoneID(key: "level:a:6") == first)
    }

    @Test func consumingReturnsTheIDOnlyOnce() throws {
        var game = TrainerGame()
        let id = game.registerAnalyticsMilestone(key: "evolution:a:Ivysaur")

        let shown = game.consumeAnalyticsMilestone(key: "evolution:a:Ivysaur")
        let shownAgain = game.consumeAnalyticsMilestone(key: "evolution:a:Ivysaur")

        #expect(shown == id)
        #expect(shownAgain == nil)
    }

    @Test func registryKeepsOnlyTheNewestEntries() throws {
        var game = TrainerGame()

        for index in 0...TrainerGame.maximumAnalyticsMilestones {
            game.registerAnalyticsMilestone(key: "level:a:\(index)")
        }

        #expect(game.analyticsMilestoneID(key: "level:a:0") == nil)
        #expect(game.analyticsMilestoneID(key: "level:a:\(TrainerGame.maximumAnalyticsMilestones)") != nil)
    }

    @Test func registrySurvivesEncodingAndLegacySavesDecodeWithoutIt() throws {
        var game = TrainerGame()
        let legacy = try JSONEncoder().encode(game)
        #expect(!String(decoding: legacy, as: UTF8.self).contains("analyticsMilestones"))
        let id = game.registerAnalyticsMilestone(key: "move:a:22")

        let decoded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))

        #expect(decoded.analyticsMilestoneID(key: "move:a:22") == id)
        #expect(try JSONDecoder().decode(TrainerGame.self, from: legacy).analyticsMilestoneID(key: "move:a:22") == nil)
    }
}
