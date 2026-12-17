import Foundation
import Testing
@testable import PetDomain

struct LocalSinglePlayerTests {
    @Test func starterIgnoresTokensBeforeSelection() throws {
        var game = TrainerGame()
        game.establishTokenBaseline(400_000_000, resetsGrowth: false)
        game.chooseLocalStarter("Bulbasaur", seed: 4, tokenBaseline: 400_500_000)
        _ = game.applyTokens(400_500_000)
        #expect(game.active?.progression.profile.level == 5)
        #expect(game.active?.progression.profile.experience == 500)
        #expect(game.active?.learning?.pending.isEmpty == true)
        // A stale scan already in flight cannot rewind the new baseline.
        _ = game.applyTokens(400_400_000)
        #expect(game.processedTokens == 400_500_000)
        _ = game.applyTokens(400_501_000)
        #expect(game.active?.progression.profile.experience == 501)
        let original = game.active?.id
        game.chooseLocalStarter("Squirtle", tokenBaseline: 999_999_999)
        #expect(game.active?.id == original)
        #expect(game.processedTokens == 400_501_000)
    }

    @Test func dialogueSeparatesAttackEffectAndOpponentAction() throws {
        var random = LocalBattleRandom(state: 1)
        var player = GamePokemon(species: "Squirtle", level: 50)
        player.refreshLocalStats(random: &random)
        player.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 33 })]
        var opponent = GamePokemon(species: "Geodude", level: 50)
        opponent.refreshLocalStats(random: &random)
        opponent.moves = player.moves
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0, onStep: { steps.append($0) })
        #expect(steps.count >= 3)
        #expect(steps[0].move != nil)
        #expect(steps[0].playerActs)
        #expect(steps[1].move == nil)
        #expect(steps[2].move != nil)
        #expect(!steps[2].playerActs)
        #expect(steps[0].message == "꼬부기의 몸통박치기!")
        #expect(steps[1].message == "효과가 별로인 듯하다…")
        #expect(steps[2].message == "야생 꼬마돌의 몸통박치기!")
        #expect(steps.allSatisfy { !$0.message.contains("\n") })
        #expect(steps[0].initialOpponentHP == opponent.hp)
        #expect(steps[0].initialOpponentHP! > steps[0].opponent.hp)
        #expect(steps[1].initialOpponentHP == nil)
        #expect(steps[2].initialPlayerHP == steps[0].player.hp)
        #expect(steps[0].player.hp > steps[2].player.hp)
        #expect(steps[0].opponent.hp == steps[2].opponent.hp)
    }
    @Test func pinnedCatalogAndStarterStats() throws {
        #expect(LocalBattleCatalog.stats.species.count == 251)
        #expect(LocalBattleCatalog.battle.species.count == 251)
        var game = TrainerGame()
        game.chooseLocalStarter("Charmander", seed: 4)
        let pet = try #require(game.active)
        #expect(pet.serverStats?.ivs.count == 6)
        #expect(pet.hp == pet.maxHP)
        #expect(pet.maxHP < 30)
        #expect(!game.serverAuthority)
    }

    @Test func encounterThresholdCooldownAndNoDuplicateGrowth() throws {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 1)
        let now = Date(timeIntervalSince1970: 1_000_000)
        game.establishTokenBaseline(0, resetsGrowth: false)
        let below = game.applyTokens(29_999, now: now)
        #expect(!below)
        let reached = game.applyTokens(30_000, now: now)
        #expect(reached)
        let encounter = try #require(game.pendingEncounter)
        #expect(encounter.pokemon.serverStats?.ivs.count == 6)
        let previous = game
        _ = game.applyTokens(30_000, now: now)
        #expect(game == previous)
        game.performLocalCommand(.runAway, now: now)
        let early = game.applyTokens(60_000, now: now.addingTimeInterval(179))
        #expect(!early)
        let ready = game.applyTokens(60_000, now: now.addingTimeInterval(180))
        #expect(ready)
    }

    @Test func localTokensGrowTheActivePokemonNineFifthsAsFast() throws {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 1)
        game.establishTokenBaseline(0, resetsGrowth: false)
        let before = try #require(game.active).progression.profile.experience
        _ = game.applyTokens(1_000)  // Lv.5 costs 1,000 per point; 1,000 tokens count as 1,800
        #expect(game.active?.progression.profile.experience == before + 1)
        _ = game.applyTokens(1_200)  // 800 left over + 200 × 1.8 reaches the next point
        #expect(game.active?.progression.profile.experience == before + 2)
    }

    @Test func commandsAndRandomStreamSurviveRestart() throws {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 2)
        game.performLocalCommand(.startGym(.boulder), seed: 123)
        #expect(game.battle?.gym?.remainingOpponents.count == 1)
        var restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        let now = Date(timeIntervalSince1970: 1234)
        game.performLocalCommand(.strike(slot: 0), now: now)
        restored.performLocalCommand(.strike(slot: 0), now: now)
        #expect(game == restored)
        let balls = game.balls
        game.performLocalCommand(.capture(ball: .pokeBall))
        #expect(game.balls == balls)
        #expect(game.gymBadgeTier == 0)
        game.performLocalCommand(.forfeitGym)
        #expect(game.battle == nil)
        #expect(game.gymBadgeTier == 0)
    }

    @Test func shopSellsNothingWhileAWildEncounterWaits() throws {
        var game = try JSONDecoder().decode(TrainerGame.self, from: Data(SaveFixture.wildBattle.json.utf8))
        #expect(!game.canShop)
        #expect(game.purchasableQuantity(of: .potion) == 0)
        game.performLocalCommand(.purchase(.potion, quantity: 1))
        #expect(game.money == 3_000)
        #expect(game.potions == 2)
    }

    @Test func purchaseRecoveryAndRestEligibility() throws {
        var game = TrainerGame()
        game.chooseLocalStarter("Charmander", seed: 3)
        game.performLocalCommand(.purchase(.ether, quantity: 1))
        #expect(game.money == 4_800)
        #expect(game.ethers == 2)
        let potions = game.potions
        game.performLocalCommand(.useItem(.potion, on: nil, moveSlot: nil))
        #expect(game.potions == potions)
        game.performLocalCommand(.startGym(.boulder), seed: 13)
        game.performLocalCommand(.strike(slot: 0))
        game.performLocalCommand(.forfeitGym)
        let now = Date(timeIntervalSince1970: 1000)
        game.performLocalCommand(.rest, now: now)
        #expect(game.active?.hp == game.active?.maxHP)
        let rest = game.lastFreeRestAt
        game.performLocalCommand(.rest, now: now.addingTimeInterval(10))
        #expect(game.lastFreeRestAt == rest)
    }

    @Test func desktopRewardsArePersistedAndBounded() throws {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 8)
        let now = Date(timeIntervalSince1970: 1000)
        for _ in 0..<2 { game.applyDesktopActivity(seconds: 30, now: now) }
        #expect(game.active?.progression.profile.experience == 501)
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.localDesktopXP == 1)
        for _ in 0..<200 { game.applyDesktopActivity(seconds: 30, now: now) }
        #expect(game.localDesktopXP == 60)
        #expect(game.active?.progression.profile.experience == 560)
        #expect(game.pendingEncounter != nil)
    }

    @Test func mixedActivityUsesOneSharedEncounterGauge() throws {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 8)
        game.establishTokenBaseline(0, resetsGrowth: false)
        _ = game.applyTokens(10_000)
        for _ in 0..<6 { game.applyDesktopActivity(seconds: 30) }
        game.applyDesktopActivity(seconds: 19)
        #expect(game.pendingEncounter == nil)
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(game.encounterXP == 299 && game.encounterProgressRemainder == 0)
        game.applyDesktopActivity(seconds: 1)
        #expect(game.pendingEncounter != nil)
        #expect(game.encounterXP == 0)
        #expect(game.encounterProgressRemainder == 0)
    }

    @Test func desktopActivityFillsTheGaugeIn300Seconds() {
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 8)
        let now = Date(timeIntervalSince1970: 1_000_000)
        for _ in 0..<9 { game.applyDesktopActivity(seconds: 30, now: now) }
        game.applyDesktopActivity(seconds: 29, now: now)
        #expect(game.pendingEncounter == nil)
        game.applyDesktopActivity(seconds: 1, now: now)
        #expect(game.pendingEncounter != nil)
    }

    @Test func gymVictoryRequiresEntirePartyAndAwardsOnlyOnce() throws {
        var initial = TrainerGame()
        initial.chooseLocalStarter("Squirtle", seed: 9)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(initial)) as? [String: Any])
        var pets = try #require(json["pokemon"] as? [[String: Any]])
        var progression = try #require(pets[0]["progression"] as? [String: Any])
        progression["profile"] = ["speciesName": "Squirtle", "level": 100, "experience": 10_000]
        pets[0]["progression"] = progression
        var stats = try #require(pets[0]["serverStats"] as? [String: Any])
        stats["values"] = [500, 500, 500, 500, 500, 500]
        pets[0]["serverStats"] = stats; pets[0]["hp"] = 500
        json["pokemon"] = pets
        var game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        game.performLocalCommand(.startGym(.boulder), seed: 10)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        #expect(game.gymBadgeTier == 0)
        for _ in 0..<20 where game.battle != nil { game.performLocalCommand(.strike(slot: 0)) { steps.append($0) } }
        #expect(game.battle == nil)
        // Lv.100 earns nothing: no EXP line, no EXP gauge step, and the save keeps 10,000 EXP.
        #expect(steps.contains { $0.message.contains("쓰러졌다") })
        #expect(!steps.contains { $0.experienceAward != nil || $0.message.contains("경험치") })
        #expect(game.pokemon[0].progression.profile.experience == 10_000)
        #expect(game.gymBadgeTier == 1)
        #expect(game.message == "웅에게 승리했다!\n\(GymBadge.boulder.victoryDialogue)\n상금으로 1680원을 손에 넣었다!\n그레이배지를 받았다!\nTM80 스톤샤워를 받았다!")
        game.performLocalCommand(.strike(slot: 0))
        game.performLocalCommand(.startGym(.boulder))
        #expect(game.gymBadgeTier == 1)
        #expect(game.battle == nil)
        #expect(game.money == 6_680)
    }
}
