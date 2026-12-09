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
        let machines: [InventoryItem] = [.tm80, .tm03, .tm34, .tm19, .tm06, .tm29, .tm50, .tm26]
        let moves = [157, 352, 351, 202, 92, 94, 315, 89]
        let types = ["rock", "water", "electric", "grass", "poison", "psychic", "fire", "ground"]
        for (index, badge) in GymBadge.allCases.enumerated() {
            var game = try fixture(badge: badge, cleared: Array(GymBadge.allCases.prefix(index)))
            let before = game.money
            game.performLocalCommand(.strike(slot: 0))
            #expect(game.battle == nil)
            #expect(game.earnedGymBadges.last?.badge == badge)
            #expect(game.money == before + amounts[index])
            #expect(game.message.contains("상금으로 \(amounts[index])원을 손에 넣었다!"))
            let machine = machines[index]
            #expect(machine.technicalMachineMoveID == moves[index])
            #expect(machine.technicalMachineType == types[index])
            #expect(game.inventory.bagItems(in: .technicalMachines) == [machine])
            #expect(game.inventory.quantity(of: machine) == 1)
            #expect(game.message.contains(machine.displayName))
            let shopNotice = L10n.t("이제 프렌들리숍에서 진화의 돌을 살 수 있어요.")
            #expect(game.message.split(separator: "\n").contains(Substring(shopNotice)) == (badge == .rainbow))
            #expect(game.inventory.quantity(of: .masterBall) == (badge == .earth ? 1 : 0))
            #expect(game.message.contains(L10n.t("마스터볼을 얻었다!")) == (badge == .earth))
            // The eighth badge ends with the rumour that reveals Green; nothing hints at it before.
            #expect(game.message.hasSuffix(L10n.t("어딘가에 무시무시하게 강한 트레이너가 나타났다는 소문이 들린다…")) == (badge == .earth))
            #expect(game.message.contains(L10n.t("관장들이 한층 강해진 포켓몬으로 재대결을 기다린다는 소문이 들린다…")) == (badge == .earth))
            let committed = game
            game.performLocalCommand(.strike(slot: 0))
            #expect(game == committed)
            let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
            #expect(restored.inventory.quantity(of: .masterBall) == committed.inventory.quantity(of: .masterBall))
            #expect(restored.money == committed.money)
            #expect(restored.inventory.quantity(of: machine) == 1)
            let used = game.useItem(machine)
            #expect(!used && game == committed)
        }
    }

    @Test(arguments: [false, true])
    func finalGymWinRecoversTheWholeParty(rematch: Bool) throws {
        var game = try fixture(badge: .boulder, cleared: rematch ? GymBadge.allCases : [])
        if rematch {
            game.battle?.gym = GymChallenge(gymId: GymBadge.boulder.rawValue, rulesVersion: GymRematch.rulesVersion,
                                            remainingOpponents: [], opponentCount: 1)
        }
        game.pokemon[0].hp -= 10
        var reserve = GamePokemon(species: "Pikachu", level: 20)
        reserve.hp = 0
        reserve.status = .sleep
        reserve.moves = game.pokemon[0].moves
        reserve.moves[0].pp = 0
        game.pokemon.append(reserve)

        game.performLocalCommand(.strike(slot: 0))

        #expect(game.battle == nil)
        for member in game.pokemon {
            #expect(member.hp == member.maxHP)
            #expect(member.status == nil)
            #expect(member.moves.allSatisfy { $0.pp == $0.maxPP })
        }
    }

    @Test(arguments: [false, true]) func allLeadersAppearAfterVictoryAnnouncement(rematch: Bool) throws {
        for (index, badge) in GymBadge.allCases.enumerated() {
            var game = try fixture(badge: badge, cleared: rematch ? GymBadge.allCases : Array(GymBadge.allCases.prefix(index)))
            if rematch {
                game.battle?.gym = GymChallenge(gymId: badge.rawValue, rulesVersion: GymRematch.rulesVersion,
                    remainingOpponents: [], opponentCount: 1)
            }
            var steps = [LocalBattleStep]()
            game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
            let entry = try #require(steps.firstIndex { $0.trainerAppearance == .entering })
            #expect(entry > 0)
            #expect(steps.prefix(entry).allSatisfy { $0.trainerAppearance == nil })
            #expect(steps[entry - 1].message.contains(badge.leaderName))
            #expect(rematch ? steps[entry].message.contains("상금") : steps[entry].message == badge.victoryDialogue)
            #expect(steps[entry...].allSatisfy { $0.gymID == badge.rawValue && $0.opponent.hp == 0 })
            #expect(steps.dropFirst(entry + 1).allSatisfy { $0.trainerAppearance == .standing })
        }
    }

    @Test func previouslySavedSkillSwapRemainsItsOwnPsychicMachine() throws {
        let data = Data(#"{"stacks":["tm48",1]}"#.utf8)
        let saved = try JSONDecoder().decode(Inventory.self, from: data)
        #expect(saved.bagItems(in: .technicalMachines) == [.tm48])
        #expect(saved.quantity(of: .tm29) == 0)
        #expect(InventoryItem.tm48.technicalMachineMoveID == 285)
        #expect(InventoryItem.tm48.technicalMachineType == InventoryItem.tm29.technicalMachineType)
        #expect(L10n.with(.korean) { InventoryItem.tm29.displayName == "TM29 사이코키네시스" })
    }

    @Test func intermediateDuplicateOutOfOrderAndForfeitDoNotPayPrize() throws {
        var intermediate = try fixture(badge: .boulder, cleared: [], intermediate: true)
        intermediate.performLocalCommand(.strike(slot: 0)) { #expect($0.trainerAppearance == nil) }
        #expect(intermediate.battle != nil && intermediate.money == 3000 && intermediate.earnedGymBadges.isEmpty)
        #expect(intermediate.pokemon[0].moves[0].pp == 19)
        #expect(intermediate.inventory.bagItems(in: .technicalMachines).isEmpty)
        for cleared in [[GymBadge.boulder], []] {
            var invalid = try fixture(badge: cleared.isEmpty ? .cascade : .boulder, cleared: cleared)
            invalid.performLocalCommand(.strike(slot: 0))
            #expect(invalid.money == 3000)
            #expect(!invalid.message.contains("상금으로"))
            #expect(invalid.inventory.bagItems(in: .technicalMachines).isEmpty)
        }
        var forfeited = try fixture(badge: .boulder, cleared: [])
        forfeited.performLocalCommand(.forfeitGym) { #expect($0.trainerAppearance == nil) }
        #expect(forfeited.money <= 3000 && forfeited.earnedGymBadges.isEmpty)
        #expect(!forfeited.message.contains("원을 받았다!"))
        #expect(forfeited.inventory.bagItems(in: .technicalMachines).isEmpty)
    }

    /// Forfeiting is a defeat (kanto-gyms contract; spec 2026-11-28-gym-challenge-confirmation): the same money loss and
    /// blackout pages as `resolveLocalDefeat`, without the fainting lines. Spec 2026-12-09-gym-forfeit-keeps-damage: no
    /// Pokémon Center pages and no recovery, so HP, PP and status stay as the battle left them. A rematch loses nothing.
    @Test func forfeitTakesTheDefeatPenaltyItAnnounced() throws {
        var game = try fixture(badge: .boulder, cleared: [])
        let id = try #require(game.activeID)
        game.pokemon[0].hp = 1; game.pokemon[0].moves[0].pp = 0; game.pokemon[0].status = .poison
        let announced = try #require(game.localForfeitMoneyLoss)
        #expect(announced == LocalDefeatPolicy.moneyLoss(highestLevel: 100, badges: 0, money: 3000) && announced > 0)
        var lines: [String] = []
        game.performLocalCommand(.forfeitGym) { lines.append($0.message) }
        #expect(game.battle == nil && game.earnedGymBadges.isEmpty && game.money == 3000 - announced)
        let kept = try #require(game.pokemon.first { $0.id == id })
        #expect(kept.hp == 1 && kept.moves[0].pp == 0 && kept.status == .poison)
        #expect(lines.contains(L10n.t("눈앞이 깜깜해졌다!")))
        #expect(!lines.contains { $0 == L10n.t("상처 입고 쓰러진\n포켓몬을 보호하며\n포켓몬센터로\n서둘러 돌아왔다…") || $0 == L10n.t("포켓몬의 체력이\n모두 회복되었다!") })
        #expect(lines.contains(L10n.t("상금으로 ¥{loss|을/를} 건네주었다!", ["loss": "\(announced)"])))
        #expect(!lines.contains(L10n.t("더 이상 싸울 수 있는 포켓몬이 없다!")))
        #expect(game.localForfeitMoneyLoss == nil)

        var rematch = try fixture(badge: .boulder, cleared: [])
        rematch.battle?.gym = GymChallenge(gymId: GymBadge.boulder.rawValue, rulesVersion: GymRematch.rulesVersion,
                                           remainingOpponents: [], opponentCount: 1)
        #expect(rematch.localForfeitMoneyLoss == 0)
        rematch.performLocalCommand(.forfeitGym)
        #expect(rematch.money == 3000 && rematch.battle == nil)
    }

    @Test func gymPrizeCapsWallet() throws {
        var game = try fixture(badge: .boulder, cleared: [], money: 999_950)
        game.performLocalCommand(.strike(slot: 0))
        #expect(game.money == 999_999 && game.earnedGymBadges.count == 1)
    }

    @Test func existingBadgesDoNotBackfillAndPayDayRemainsSeparate() throws {
        var game = try fixture(badge: .boulder, cleared: [], payDay: 25)
        game.performLocalCommand(.strike(slot: 0))
        #expect(game.money == 3000 + 1680 + 25)
        #expect(game.message.contains("상금으로 1680원을 손에 넣었다!"))
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.money == game.money)
        var historical = try fixture(badge: .cascade, cleared: [.boulder])
        historical.performLocalCommand(.refreshLearning)
        #expect(historical.money == 3000)
        #expect(historical.inventory.bagItems(in: .technicalMachines).isEmpty)
    }
}
