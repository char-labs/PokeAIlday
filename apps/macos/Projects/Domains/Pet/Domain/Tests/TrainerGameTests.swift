import Foundation
import Testing
@testable import PetDomain

struct TrainerGameTests {
    @Test func encounterRequires7500NewTokens() {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        _ = game.applyTokens(0)
        let belowThreshold = game.applyTokens(7_499)
        #expect(!belowThreshold)
        #expect(game.encounterXP == 74)
        let reachedThreshold = game.applyTokens(7_500)
        #expect(reachedThreshold)
        #expect(game.encounterXP == 0)
    }

    @Test func waitingDoesNotBankEncountersAndGrowthContinues() {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        let start = Date(timeIntervalSince1970: 1_000_000)
        _ = game.applyTokens(0, now: start)
        let initialAppearance = game.applyTokens(30_000, now: start)
        #expect(initialAppearance)
        #expect(game.encounterXP == 0)
        let encounter = game.pendingEncounter
        let level = game.active?.progression.profile.level ?? 0
        let waitingAppearance = game.applyTokens(330_000, now: start.addingTimeInterval(3_600))
        #expect(!waitingAppearance)
        #expect(game.pendingEncounter == encounter)
        #expect(game.encounterXP == 0)
        #expect((game.active?.progression.profile.level ?? 0) > level)
        game.runAway(now: start.addingTimeInterval(3_600))
        let withoutNewTokens = game.createEncounterIfReady(now: start.addingTimeInterval(4_801))
        #expect(!withoutNewTokens)
        let belowNextThreshold = game.applyTokens(337_499, now: start.addingTimeInterval(4_801))
        #expect(!belowNextThreshold)
        let nextAppearance = game.applyTokens(337_500, now: start.addingTimeInterval(4_801))
        #expect(nextAppearance)
    }

    @Test func battleActivityDoesNotPrepareAnotherEncounter() {
        var game = TrainerGame()
        game.chooseStarter("Squirtle")
        _ = game.applyTokens(0)
        _ = game.applyTokens(7_500)
        game.startBattle()
        let appearedDuringBattle = game.applyTokens(107_500)
        #expect(!appearedDuringBattle)
        #expect(game.battle != nil)
        #expect(game.encounterXP == 0)
    }

    @Test func legacyQueuedProgressIsClearedOnRestore() throws {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        _ = game.applyTokens(0)
        _ = game.applyTokens(7_500)
        let data = try JSONEncoder().encode(game)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["encounterXP"] = 500
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(restored.pendingEncounter != nil)
        #expect(restored.encounterXP == 0)
        object.removeValue(forKey: "pendingEncounter")
        let idle = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(idle.encounterXP == TrainerGame.localEncounterCredits) // Decoding caps at the larger (local) gauge; online play re-caps to 75.
        let original = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let encounter = try #require(original["pendingEncounter"] as? [String: Any])
        object["pendingCapturedPokemon"] = encounter["pokemon"]
        var awaitingRoster = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(awaitingRoster.encounterXP == 0)
        let appearedWhileResolvingRoster = awaitingRoster.applyTokens(107_500)
        #expect(!appearedWhileResolvingRoster)
        #expect(awaitingRoster.encounterXP == 0)
    }

    @Test func starterIsChosenOnlyOnceAndTokensAwardExperience() {
        var game = TrainerGame()
        let beforeStarter = game.applyTokens(10_000)
        #expect(!beforeStarter)
        game.chooseStarter("Charmander")
        game.chooseStarter("Bulbasaur")
        let baseline = game.applyTokens(10_000)
        #expect(!baseline)
        _ = game.applyTokens(110_000)
        #expect(game.active?.name == "Charmander")
        #expect(game.active?.progression.profile.level == 6)
        #expect(game.active?.hp == game.active?.maxHP)
        #expect(game.pendingEncounter != nil)
        let duplicate = game.applyTokens(110_000)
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

    @Test func aNewAdventureStartsWithFiveThousand() {
        var game = TrainerGame()
        game.chooseStarter("Charmander")
        #expect(game.money == 5_000)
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
        #expect(game.money == 5_000)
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
        #expect(game.money == 4_500)
        #expect(game.potions == 3)
        #expect(game.ethers == 2)
        game.freeRest(now: start)
        #expect(game.lastFreeRestAt == start)
        game.freeRest(now: start.addingTimeInterval(30))
        #expect(game.lastFreeRestAt == start)
        game.freeRest(now: start.addingTimeInterval(1_200))
        #expect(game.lastFreeRestAt == start.addingTimeInterval(1_200))
    }

    @Test func shopQuantityIsCappedByMoneyAndBagAndBuysAllOrNothing() {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        let balls = game.inventory.quantity(of: .pokeBall)
        #expect(game.purchasableQuantity(of: .pokeBall) == min(game.money / 200, Inventory.maximumQuantity - balls))
        let money = game.money
        let overLimit = game.purchase(.pokeBall, quantity: game.purchasableQuantity(of: .pokeBall) + 1)
        let zero = game.purchase(.pokeBall, quantity: 0)
        #expect(!overLimit && !zero)
        #expect(game.money == money)
        let bought = game.purchase(.pokeBall, quantity: 10)
        #expect(bought)
        #expect(game.money == money - 2_000 && game.inventory.quantity(of: .pokeBall) == balls + 10)
        #expect(game.message.contains("10"))
    }

    @Test func gymBadgesAreAwardedInLeaderOrderAndPersist() throws {
        var game = TrainerGame()

        _ = game.applyGymBattleResult(.init(badge: .cascade, outcome: .victory, resolvedAt: Date(timeIntervalSince1970: 2_000)))
        #expect(game.earnedGymBadges.isEmpty)

        _ = game.applyGymBattleResult(.init(badge: .boulder, outcome: .victory, resolvedAt: Date(timeIntervalSince1970: 1_000)))
        _ = game.applyGymBattleResult(.init(badge: .boulder, outcome: .victory, resolvedAt: Date(timeIntervalSince1970: 1_500)))
        _ = game.applyGymBattleResult(.init(badge: .cascade, outcome: .victory, resolvedAt: Date(timeIntervalSince1970: 2_000)))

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
        let lockedPurchase = game.purchase(.greatBall)
        #expect(!lockedPurchase)

        _ = game.applyGymBattleResult(.init(badge: .boulder, outcome: .victory))
        _ = game.applyGymBattleResult(.init(badge: .cascade, outcome: .victory))
        _ = game.applyTokens(0)
        let growthStart = Date(timeIntervalSince1970: 1_700_000_000)
        _ = game.applyTokens(200_000, now: growthStart)
        _ = game.applyTokens(440_000, now: growthStart.addingTimeInterval(86_400))
        #expect(game.active?.progression.profile.level == 8)

        let moneyBefore = game.money
        let unlockedPurchase = game.purchase(.greatBall)
        #expect(unlockedPurchase)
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

    @Test func statusCuresPersistAndOnlyConsumeForMatchingStatus() throws {
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        let activeID = try #require(game.active?.id)
        let appliedPoison = game.applyStatus(.poison, to: activeID)
        #expect(appliedPoison)
        let boughtAntidote = game.purchase(.antidote)
        #expect(boughtAntidote)
        let boughtBurnHeal = game.purchase(.burnHeal)
        #expect(boughtBurnHeal)

        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.active?.status == .poison)

        var cured = restored
        let burnHealCount = cured.inventory.quantity(of: .burnHeal)
        let usedWrongCure = cured.useItem(.burnHeal)
        #expect(!usedWrongCure)
        #expect(cured.inventory.quantity(of: .burnHeal) == burnHealCount)
        let usedAntidote = cured.useItem(.antidote)
        #expect(usedAntidote)
        #expect(cured.active?.status == nil)
    }

    @Test func legacyPokemonWithoutStatusDecodesAsHealthy() throws {
        let pokemon = GamePokemon(species: "Squirtle")
        var legacyPayload = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(pokemon)) as? [String: Any]
        )
        legacyPayload.removeValue(forKey: "status")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyPayload)

        let restored = try JSONDecoder().decode(GamePokemon.self, from: legacyData)

        #expect(restored.status == nil)
    }

    @Test func matchingCureInWildBattleConsumesTurn() throws {
        var game = TrainerGame()
        game.chooseStarter("Charmander")
        let activeID = try #require(game.active?.id)
        _ = game.applyStatus(.paralysis, to: activeID)
        _ = game.purchase(.paralyzeHeal)
        _ = game.applyTokens(0)
        _ = game.applyTokens(10_000)
        game.startBattle()
        let hpBefore = try #require(game.active?.hp)

        let usedCure = game.useItem(.paralyzeHeal)

        #expect(usedCure)
        #expect(game.active?.status == nil)
        #expect((game.active?.hp ?? hpBefore) < hpBefore)
    }

    @Test func generationIVCaptureUsesStatusAndFourDeterministicUInt16Rolls() {
        #expect(CapturePolicy.modifiedCatchValue(
            currentHP: 1,
            maxHP: 30,
            baseCatchRate: 45,
            ball: .greatBall,
            status: .poison
        ) == 97)
        #expect(CapturePolicy.shakeThreshold(forModifiedCatchValue: 97) == 52_428)

        let awake = CapturePolicy.resolve(
            currentHP: 1,
            maxHP: 30,
            baseCatchRate: 45,
            ball: .ultraBall,
            status: nil,
            seed: "fixed-seed"
        )
        let asleep = CapturePolicy.resolve(
            currentHP: 1,
            maxHP: 30,
            baseCatchRate: 45,
            ball: .ultraBall,
            status: .sleep,
            seed: "fixed-seed"
        )
        let repeated = CapturePolicy.resolve(
            currentHP: 1,
            maxHP: 30,
            baseCatchRate: 45,
            ball: .ultraBall,
            status: .sleep,
            seed: "fixed-seed"
        )
        let guaranteed = CapturePolicy.resolve(
            currentHP: 1,
            maxHP: 30,
            baseCatchRate: 255,
            ball: .ultraBall,
            status: .sleep,
            seed: "different-seed"
        )

        #expect(asleep.modifiedCatchValue > awake.modifiedCatchValue)
        #expect(asleep.rolls == repeated.rolls)
        #expect(asleep.success == repeated.success)
        #expect(guaranteed.success)
        #expect(guaranteed.shakes == 4)
    }

    @Test func onlyNextGymVictoryResultAwardsBadge() {
        var game = TrainerGame()
        let time = Date(timeIntervalSince1970: 3_000)

        let lossApplied = game.applyGymBattleResult(.init(badge: .boulder, outcome: .defeat, resolvedAt: time))
        #expect(!lossApplied)
        let wrongBadgeApplied = game.applyGymBattleResult(.init(badge: .cascade, outcome: .victory, resolvedAt: time))
        #expect(!wrongBadgeApplied)
        let victoryApplied = game.applyGymBattleResult(.init(badge: .boulder, outcome: .victory, resolvedAt: time))
        #expect(victoryApplied)
        let duplicateApplied = game.applyGymBattleResult(.init(badge: .boulder, outcome: .victory, resolvedAt: time))
        #expect(!duplicateApplied)
        #expect(game.earnedGymBadges.map(\.badge) == [.boulder])
        #expect(game.earnedGymBadges.first?.earnedAt == time)
    }
}
