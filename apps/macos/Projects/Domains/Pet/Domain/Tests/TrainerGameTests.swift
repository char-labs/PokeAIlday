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

    @Test func encounterAndBattleStateSurvivePersistence() throws {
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
        restored.resolveVictory(capture: false)
        #expect(restored.pokemon.count == 1)
        #expect(restored.balls == 5)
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

    @Test func gymBadgesAreAwardedInLeaderOrderAndPersist() throws {
        var game = TrainerGame()

        game.awardGymBadge(.cascade, earnedAt: Date(timeIntervalSince1970: 2_000))
        #expect(game.earnedGymBadges.isEmpty)

        game.awardGymBadge(.boulder, earnedAt: Date(timeIntervalSince1970: 1_000))
        game.awardGymBadge(.boulder, earnedAt: Date(timeIntervalSince1970: 1_500))
        game.awardGymBadge(.cascade, earnedAt: Date(timeIntervalSince1970: 2_000))

        #expect(game.gymBadgeTier == 2)
        #expect(game.earnedGymBadges.map(\.badge) == [.boulder, .cascade])
        #expect(game.earnedGymBadges.first?.earnedAt == Date(timeIntervalSince1970: 1_000))

        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.earnedGymBadges == game.earnedGymBadges)
    }

    @Test func inventoryAndStoreKeepLegacySuppliesAndEnforceBadgeAndLevelGates() {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")

        #expect(game.inventory.quantity(of: .pokeBall) == 5)
        #expect(game.inventory.quantity(of: .potion) == 2)
        #expect(!game.purchase(.greatBall))

        game.awardGymBadge(.boulder)
        game.awardGymBadge(.cascade)
        _ = game.applyTokens(0)
        _ = game.applyTokens(30_000)
        #expect(game.active?.progression.profile.level == 8)

        let moneyBefore = game.money
        #expect(game.purchase(.greatBall))
        #expect(game.money == moneyBefore - 600)
        #expect(game.inventory.quantity(of: .greatBall) == 1)
    }

    @Test func capturePolicyRewardsLowHealthAndBetterBalls() {
        let fullHealth = CapturePolicy.chance(
            currentHP: 20,
            maxHP: 20,
            baseCatchRate: 120,
            ball: .pokeBall
        )
        let weakenedGreatBall = CapturePolicy.chance(
            currentHP: 1,
            maxHP: 20,
            baseCatchRate: 120,
            ball: .greatBall
        )

        #expect(weakenedGreatBall > fullHealth)
        #expect(CapturePolicy.ballMultiplier(for: .ultraBall) == 2)
    }
}
