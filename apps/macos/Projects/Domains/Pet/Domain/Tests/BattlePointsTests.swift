import Foundation
import Testing
@testable import PetDomain

/// Battle Frontier BP (docs/specs/2026-11-30-lounge-frontier-bp.md). Stock and prices: HGSS scr_seq_0076_D32.s;
/// the 9999 cap: FrontierData_BattlePointAction (asm/unk_0202D230.s, 0x270F). Link-battle BP is an app rule.
struct BattlePointsTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func game(points: Int) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        game.battlePoints = points
        return game
    }

    private func peer() -> TradeTrainer { TradeTrainer(TrainerProfile(name: "레드", appearance: .male, id: UUID())) }

    @Test func aSaveFromBeforeBPOpensWithNoneAndKeepsWhatItEarns() throws {
        var game = game(points: 0)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any] ?? [:]
        #expect(json["battlePoints"] == nil)
        json.removeValue(forKey: "battlePoints")
        let old = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.battlePoints == 0)
        game.battlePoints = 42
        #expect(try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game)).battlePoints == 42)
    }

    /// Left: the five Kanto stones and the Sun Stone (Johto stage 3). Right: every TM in the app, in number order; the six HGSS also sells keep
    /// their original prices.
    @Test func theClerksSellTheStonesAndEveryTM() {
        #expect(BattlePointCounter.items.offers.prefix(6).map(\.item) == [.fireStone, .waterStone, .thunderStone, .moonStone, .leafStone, .sunStone])
        // Every vitamin, held item and berry the app carries is on the left counter, once.
        let prizes = InventoryItem.allCases.filter { [.vitamins, .heldItems, .berries].contains($0.category) }
        #expect(Set(BattlePointCounter.items.offers.dropFirst(6).map(\.item)) == Set(prizes))
        #expect(BattlePointCounter.items.offers.count == 6 + prizes.count)
        let hgss: [InventoryItem: Int] = [.protein: 1, .focusSash: 48, .whiteHerb: 32, .toxicOrb: 16]
        for (item, price) in hgss { #expect(TrainerGame.battlePointOffer(for: item)?.price == price) }
        let machines = InventoryItem.allCases.filter { $0.technicalMachineMoveID != nil && !$0.isHiddenMachine }
        #expect(BattlePointCounter.technicalMachines.offers.map(\.item) == machines)
        let original: [InventoryItem: Int] = [.tm40: 40, .tm31: 40, .tm81: 64, .tm26: 80, .tm30: 64, .tm06: 32,
            .tm04: 48, .tm36: 80, .tm59: 80, .tm61: 32, .tm71: 80, .tm73: 32]
        for (item, price) in original { #expect(TrainerGame.battlePointOffer(for: item)?.price == price) }
        // 2026-12-03: the popular TMs added on request, each one the battle engine can run.
        #expect(machines.count == 38 && [.tm35, .tm24, .tm14].allSatisfy(machines.contains))
        for machine in machines { #expect(MachineLearning.move(machine) != nil, "\(machine)") }
    }

    @Test func anExchangeTakesTheBPAndGivesTheItemTogether() {
        var game = game(points: 90)
        #expect(game.exchangeableQuantity(of: .tm40) == 2)
        let result1 = game.exchangeBattlePoints(for: .tm40, quantity: 2)
        #expect(result1)
        #expect(game.battlePoints == 10)
        #expect(game.inventory.quantity(of: .tm40) == 2)
    }

    @Test func aShortBalanceAFullBagABattleOrAnItemNotSoldChangeNothing() {
        var short = game(points: 39)
        let before = short
        let result2 = short.exchangeBattlePoints(for: .tm40)
        #expect(!result2)
        #expect(short == before)

        var full = game(points: 9_999)
        full.inventory.add(.tm06, count: Inventory.maximumQuantity)
        #expect(full.exchangeableQuantity(of: .tm06) == 0)
        let result3 = full.exchangeBattlePoints(for: .tm06)
        #expect(!result3)
        #expect(full.battlePoints == 9_999)

        var notSold = game(points: 9_999)
        let result4 = notSold.exchangeBattlePoints(for: .pokeBall)
        #expect(!result4)
        #expect(notSold.battlePoints == 9_999)

        var fighting = game(points: 9_999)
        fighting.pendingEncounter = WildEncounter(pokemon: GamePokemon(species: "Caterpie", level: 2), createdAt: now)
        fighting.startBattle()
        #expect(fighting.battle != nil)
        let result5 = fighting.exchangeBattlePoints(for: .tm06)
        #expect(!result5)
    }

    @Test(arguments: [
        (6, [50, 50], [50, 50], 6), (0, [50], [50], 3), (2, [30], [44], 7), (1, [30], [45], 7),
        (5, [10, 10], [100, 100], 9), (3, [80], [20], 6),
    ])
    func aWinPaysThreeToNine(survivors: Int, own: [Int], foe: [Int], expected: Int) {
        #expect(TrainerGame.linkBattlePoints(survivors: survivors, ownLevels: own, foeLevels: foe) == expected)
    }

    @Test func onlyAWinPaysOncePerBattleAndARetractedWinTakesItBack() {
        var game = game(points: 9_995)
        let id = UUID(), other = peer()
        let result6 = game.recordLinkBattle(id: id, peer: other, outcome: .win, at: now, battlePoints: 7)
        #expect(result6)
        #expect(game.battlePoints == 9_999)
        let result7 = game.recordLinkBattle(id: id, peer: other, outcome: .win, at: now, battlePoints: 7)
        #expect(!result7)
        game.retractLinkBattle(id)
        #expect(game.battlePoints == 9_995)

        _ = game.recordLinkBattle(id: UUID(), peer: other, outcome: .loss, at: now, battlePoints: 7)
        #expect(game.battlePoints == 9_995)

        let kept = UUID()
        _ = game.recordLinkBattle(id: kept, peer: other, outcome: .win, at: now, battlePoints: 3)
        game.confirmLinkBattle(kept)
        game.retractLinkBattle(kept)
        #expect(game.battlePoints == 9_998)
    }
}
