import Foundation
import Testing
@testable import PetDomain

/// The Lounge Mart vending machine (docs/specs/2026-12-01-lounge-vending-machine.md), after HGSS
/// scr_seq_0794_T07R0106 script 3: money, then room for one, then pay and drop one; a 1-in-64 bonus can
/// follows only if there is room for it.
struct VendingMachineTests {
    @Test func aCanDropsForItsPriceAndTheBonusAddsOneMore() throws {
        for (item, price) in [(InventoryItem.freshWater, 200), (.sodaPop, 300), (.lemonade, 350)] {
            var game = try fixture(money: 1_000)
            #expect(game.vend(item, bonus: false) == .dropped(bonus: .none))
            #expect(game.money == 1_000 - price && game.inventory.quantity(of: item) == 1)
            #expect(game.vend(item, bonus: true) == .dropped(bonus: .given))
            #expect(game.money == 1_000 - 2 * price && game.inventory.quantity(of: item) == 3)
        }
    }

    /// HasEnoughMoneyImmediate comes first, then HasSpaceForItem; neither failure changes anything.
    @Test func notEnoughMoneyIsCheckedBeforeTheBag() throws {
        var poor = try fixture(money: 199, stock: [.freshWater: 99])
        #expect(poor.vend(.freshWater, bonus: true) == .notEnoughMoney)
        #expect(poor.money == 199 && poor.inventory.quantity(of: .freshWater) == 99)
        var full = try fixture(money: 1_000, stock: [.freshWater: 99])
        #expect(full.vend(.freshWater, bonus: true) == .bagFull)
        #expect(full.money == 1_000 && full.inventory.quantity(of: .freshWater) == 99)
    }

    /// The bonus checks the bag again: the can bought stays, the bonus is lost.
    @Test func aBonusWithNoRoomLeavesTheBoughtCan() throws {
        var game = try fixture(money: 1_000, stock: [.sodaPop: 98])
        #expect(game.vend(.sodaPop, bonus: true) == .dropped(bonus: .bagFull))
        #expect(game.money == 700 && game.inventory.quantity(of: .sodaPop) == 99)
    }

    /// Only the three drinks, never in a battle.
    @Test func theMachineSellsOnlyItsDrinksOutsideABattle() throws {
        var game = try fixture(money: 10_000)
        #expect(game.vend(.potion, bonus: false) == nil)
        game.battle = BattleState(wild: GamePokemon(species: "Magikarp", level: 5), log: "")
        #expect(game.vend(.freshWater, bonus: false) == nil)
        #expect(game.money == 10_000 && game.inventory.quantity(of: .potion) == 0 && game.inventory.quantity(of: .freshWater) == 0)
    }

    private func fixture(money: Int, stock: [InventoryItem: Int] = [:]) throws -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 9)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["inventory"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Inventory(stacks: stock)))
        json["money"] = money
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
