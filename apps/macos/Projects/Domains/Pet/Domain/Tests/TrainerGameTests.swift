import Foundation
import Testing
@testable import PetDomain

struct TrainerGameTests {
    @Test func starterIsChosenOnlyOnceAndTokensAwardExperience() {
        var game = TrainerGame()
        let beforeStarter = game.applyTokens(10_000)
        #expect(!beforeStarter)
        game.chooseStarter("Charmander")
        game.chooseStarter("Bulbasaur")
        let baseline = game.applyTokens(10_000)
        #expect(!baseline)
        _ = game.applyTokens(20_000)
        #expect(game.active?.name == "Charmander")
        #expect(game.active?.progression.profile.level == 6)
        #expect(game.pendingEncounter != nil)
        let duplicate = game.applyTokens(20_000)
        #expect(!duplicate)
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
        let appeared = game.applyTokens(10_000, now: start)
        #expect(appeared)
        game.startBattle()
        for _ in 0..<20 where game.battle != nil && game.battle?.wild.hp != 0 { game.useMove(at: 0, now: start) }
        #expect(game.battle?.wild.hp == 0)
        game.resolveVictory(capture: false, now: start)
        let previousBalls = game.balls
        game.buyBall()
        #expect(game.balls == previousBalls + 1)
        _ = game.applyTokens(20_000, now: start.addingTimeInterval(60))
        #expect(game.pendingEncounter == nil)
        let appearedAfterCooldown = game.createEncounterIfReady(now: start.addingTimeInterval(1_201))
        #expect(appearedAfterCooldown)
    }

    @Test func escapingClearsEncounterAndStartsCooldown() {
        var game = TrainerGame()
        game.chooseStarter("Charmander")
        let start = Date(timeIntervalSince1970: 1_000_000)
        _ = game.applyTokens(0, now: start)
        _ = game.applyTokens(10_000, now: start)
        let escapedSpecies = game.pendingEncounter?.pokemon.name

        game.runAway(now: start)

        #expect(game.pendingEncounter == nil)
        #expect(game.battle == nil)
        #expect(game.lastResolvedAt == start)
        #expect(game.money == 3_000)
        _ = game.applyTokens(20_000, now: start.addingTimeInterval(60))
        #expect(game.pendingEncounter == nil)
        #expect(escapedSpecies != nil)
    }

    @Test func purchasesAndFreeRestRespectBalanceAndCooldown() {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        let start = Date(timeIntervalSince1970: 1_000_000)
        game.buyPotion()
        game.buyEther()
        #expect(game.money == 2_300)
        #expect(game.potions == 3)
        #expect(game.ethers == 2)
        game.freeRest(now: start)
        #expect(game.lastFreeRestAt == start)
        game.freeRest(now: start.addingTimeInterval(30))
        #expect(game.lastFreeRestAt == start)
        game.freeRest(now: start.addingTimeInterval(1_200))
        #expect(game.lastFreeRestAt == start.addingTimeInterval(1_200))
    }
}
