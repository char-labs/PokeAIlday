import Foundation
import Testing
@testable import PetDomain

struct LocalGymPrizeTests {
    private func fixture(badge: GymBadge, cleared: [GymBadge], intermediate: Bool = false, payDay: Int = 0, money: Int = 3000) throws -> TrainerGame {
        var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
        var random = LocalBattleRandom(state: 1)
        var player = GamePokemon(species: "Mewtwo", level: 100)
        player.refreshLocalStats(random: &random)
        player.moves = [.init(name: "Swift", power: 10000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        let member = try #require(GymLeaderParty.party(for: badge).members.last)
        var foe = GamePokemon(species: member.species, level: member.level)
        foe.refreshLocalStats(random: &random); foe.hp = 1
        foe.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = 1; battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
        battle.gym = GymChallenge(gymId: badge.rawValue, remainingOpponents: intermediate ? [foe] : [], opponentCount: intermediate ? 2 : 1)
        battle.playerConditions = ["pay-day-money": payDay]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
        json["activeID"] = player.id.uuidString
        json["money"] = money
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        json["earnedGymBadges"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(cleared.map { EarnedGymBadge(badge: $0, earnedAt: Date(timeIntervalSince1970: 0)) }))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func allEightFinalVictoriesPayOriginalClassFormulaOnce() throws {
        let amounts = [1680, 2520, 2880, 3480, 5160, 5160, 5640, 9000]
        for (index, badge) in GymBadge.allCases.enumerated() {
            var game = try fixture(badge: badge, cleared: Array(GymBadge.allCases.prefix(index)))
            let before = game.money
            game.performLocalCommand("strike", item: "0")
            #expect(game.battle == nil)
            #expect(game.earnedGymBadges.last?.badge == badge)
            #expect(game.money == before + amounts[index])
            #expect(game.message.contains("상금으로 \(amounts[index])원을 손에 넣었다!"))
            let committed = game
            game.performLocalCommand("strike", item: "0")
            #expect(game.money == committed.money)
            #expect(try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game)).money == committed.money)
        }
    }

    @Test func intermediateDuplicateOutOfOrderAndForfeitDoNotPayPrize() throws {
        var intermediate = try fixture(badge: .boulder, cleared: [], intermediate: true)
        intermediate.performLocalCommand("strike", item: "0")
        #expect(intermediate.battle != nil && intermediate.money == 3000 && intermediate.earnedGymBadges.isEmpty)
        for cleared in [[GymBadge.boulder], []] {
            var invalid = try fixture(badge: cleared.isEmpty ? .cascade : .boulder, cleared: cleared)
            invalid.performLocalCommand("strike", item: "0")
            #expect(invalid.money == 3000)
            #expect(!invalid.message.contains("상금으로"))
        }
        var forfeited = try fixture(badge: .boulder, cleared: [])
        forfeited.performLocalCommand("forfeitGym")
        #expect(forfeited.money <= 3000 && forfeited.earnedGymBadges.isEmpty)
        #expect(!forfeited.message.contains("원을 받았다!"))
    }

    @Test func prizeDoesNotOverflowExistingSaveWalletCeiling() throws {
        var game = try fixture(badge: .boulder, cleared: [], money: 999_999_999)
        game.performLocalCommand("strike", item: "0")
        #expect(game.money == 1_000_000_000 && game.earnedGymBadges.count == 1)
    }

    @Test func existingBadgesDoNotBackfillAndPayDayRemainsSeparate() throws {
        var game = try fixture(badge: .boulder, cleared: [], payDay: 25)
        game.performLocalCommand("strike", item: "0")
        #expect(game.money == 3000 + 1680 + 25)
        #expect(game.message.contains("상금으로 1680원을 손에 넣었다!"))
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.money == game.money)
        var historical = try fixture(badge: .cascade, cleared: [.boulder])
        historical.performLocalCommand("refreshLearning")
        #expect(historical.money == 3000)
    }
}
