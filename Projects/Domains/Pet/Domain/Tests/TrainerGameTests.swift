import Foundation
import Testing
@testable import PetDomain

struct TrainerGameTests {
    @Test func starterIsChosenOnlyOnceAndTokensAwardExperience() {
        var game = TrainerGame()
        #expect(!game.applyTokens(10_000))
        game.chooseStarter("Charmander")
        game.chooseStarter("Bulbasaur")
        #expect(!game.applyTokens(10_000))
        _ = game.applyTokens(20_000)
        #expect(game.active?.name == "Charmander")
        #expect(game.active?.progression.profile.level == 6)
        #expect(game.pendingEncounter != nil)
        #expect(game.applyTokens(20_000) == false)
    }

    @Test func encounterAndCollectionSurvivePersistence() throws {
        var game = TrainerGame()
        game.chooseStarter("Squirtle")
        _ = game.applyTokens(0)
        _ = game.applyTokens(10_000)
        let saved = try JSONEncoder().encode(game)
        var restored = try JSONDecoder().decode(TrainerGame.self, from: saved)
        #expect(restored.pendingEncounter == game.pendingEncounter)
        restored.startBattle()
        for _ in 0..<20 where restored.battle?.wild.hp ?? 0 > 0 {
            restored.useMove(at: 0)
        }
        #expect(restored.battle?.wild.hp == 0)
        restored.resolveVictory(capture: true)
        #expect(restored.pokemon.count == 2)
        #expect(restored.balls == 4)
        if let caught = restored.pokemon.last { restored.chooseActive(caught.id) }
        #expect(restored.active?.id == restored.pokemon.last?.id)
    }

    @Test func ballPurchaseAndCooldown() {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        _ = game.applyTokens(0)
        let start = Date(timeIntervalSince1970: 1_000_000)
        #expect(game.applyTokens(10_000, now: start))
        game.startBattle()
        for _ in 0..<20 where game.battle != nil && game.battle?.wild.hp != 0 { game.useMove(at: 0, now: start) }
        #expect(game.battle?.wild.hp == 0)
        game.resolveVictory(capture: false, now: start)
        let previousBalls = game.balls
        game.buyBall()
        #expect(game.balls == previousBalls + 1)
        _ = game.applyTokens(20_000, now: start.addingTimeInterval(60))
        #expect(game.pendingEncounter == nil)
        #expect(game.createEncounterIfReady(now: start.addingTimeInterval(1_201)))
    }
}
