import Foundation
import Testing
@testable import PetDomain

/// Lounge Mart drink cooler (docs/specs/2026-11-30-lounge-frontier-mart-additions.md B): the HGSS vending drinks.
/// Price and HP from pret/pokeheartgold e1d5a46 `files/itemtool/itemdata/item_data.csv` (price, hp_restore_param).
struct DrinkItemTests {
    private let drinks: [(InventoryItem, price: Int, hp: Int)] = [(.freshWater, 200, 50), (.sodaPop, 300, 60), (.lemonade, 350, 80)]

    @Test func theCoolerSellsOnlyTheThreeDrinksAndTheClerkListIsUnchanged() {
        #expect(StoreCatalog.drinkOffers.map(\.item) == [.freshWater, .sodaPop, .lemonade])
        for (item, price, _) in drinks {
            #expect(StoreCatalog.offer(for: item)?.price == price)
            #expect(!StoreCatalog.offers.contains { $0.item == item })
            #expect(item.category == .medicine && item.bagPocket == .medicine)
        }
    }

    @Test func buyingChargesTheHGSSPriceAndFollowsTheShopRules() throws {
        for (item, price, _) in drinks {
            var game = try fixture(activeHP: 10)
            game.performLocalCommand(.purchase(item, quantity: 2))
            #expect(game.money == 10_000 - 2 * price)
            #expect(game.inventory.quantity(of: item) == 2)
            let saved = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
            #expect(saved == game)
            // The 99 cap and the money ceiling.
            #expect(game.purchasableQuantity(of: item) == min(97, game.money / price))
            var full = try fixture(activeHP: 10, stock: [item: 99])
            #expect(full.purchasableQuantity(of: item) == 0)
            full.performLocalCommand(.purchase(item, quantity: 1))
            #expect(full.money == 10_000 && full.inventory.quantity(of: item) == 99)
            // A battle locks the shop.
            var battling = try fixture(activeHP: 10, inBattle: true)
            #expect(battling.purchasableQuantity(of: item) == 0)
            battling.performLocalCommand(.purchase(item, quantity: 1))
            #expect(battling.money == 10_000 && battling.inventory.quantity(of: item) == 0)
        }
    }

    @Test func aDrinkHealsItsHGSSAmountOnTheFieldUpToMaximumHP() throws {
        for (item, _, hp) in drinks {
            var game = try fixture(activeHP: 10, stock: [item: 2])
            game.performLocalCommand(.useItem(item, on: nil, moveSlot: nil))
            #expect(game.active?.hp == 10 + hp)
            #expect(game.inventory.quantity(of: item) == 1)
            var nearlyFull = try fixture(activeHP: 98, stock: [item: 1])
            nearlyFull.performLocalCommand(.useItem(item, on: nil, moveSlot: nil))
            #expect(nearlyFull.active?.hp == 99 && nearlyFull.inventory.quantity(of: item) == 0)
        }
    }

    @Test func aDrinkIsKeptForAFaintedOrHealthyPokemonLikeAPotion() throws {
        for (item, _, _) in drinks {
            for hp in [0, 99] {
                var game = try fixture(activeHP: hp, stock: [item: 1])
                #expect(game.active?.localRecoveryReason(item) == (hp == 0 ? "FAINTED" : "FULL_HP"))
                game.performLocalCommand(.useItem(item, on: nil, moveSlot: nil))
                #expect(game.active?.hp == hp && game.inventory.quantity(of: item) == 1)
            }
        }
    }

    @Test func aDrinkHealsInBattleAndTakesTheTurn() throws {
        for (item, _, hp) in drinks {
            var game = try fixture(activeHP: 10, stock: [item: 1], inBattle: true)
            var steps: [LocalBattleStep] = []
            game.performLocalCommand(.useItem(item, on: nil, moveSlot: nil), onStep: { steps.append($0) })
            #expect(game.active?.hp == 10 + hp)
            #expect(game.inventory.quantity(of: item) == 0)
            #expect(steps.filter { !$0.playerActs && $0.move?.moveId == 150 }.count == 1)
            // App choice (2026-12-20): the field bar rose with the party card, so the use line shows it already full
            // instead of HGSS's second scroll (subscript_0224_BagItemRestoreHp → BATTLE_SUBSCRIPT_UPDATE_HP).
            let use = try #require(steps.first)
            #expect(use.initialPlayerHP == nil && use.player.hp == 10 + hp && use.initialOpponentHP == nil)
            #expect(InventoryCategory.battleBagPockets.contains(item.bagPocket))
        }
    }

    /// BattlePartyText_PrintUseItemEffect: revival first, then the HP restored, then the cure; nothing is saved.
    @Test func theBattlePartyScreenPreviewsTheResultWithoutUsingTheItem() throws {
        let game = try fixture(activeHP: 10, stock: [.potion: 1, .revive: 1], inBattle: true)
        let id = try #require(game.active?.id)
        let healed = try #require(game.battlePartyItemEffect(.potion, on: id))
        #expect(healed.pokemon.hp == 30 && healed.message == L10n.t("{pokemon}의 HP가 {amount} 회복되었다.",
            ["pokemon": PokemonDisplayName.name(of: healed.pokemon), "amount": "20"]))
        #expect(game.active?.hp == 10 && game.inventory.quantity(of: .potion) == 1)
        #expect(game.battlePartyItemEffect(.revive, on: id) == nil)

        let fainted = try fixture(activeHP: 0, stock: [.revive: 1], inBattle: true)
        let faintedID = try #require(fainted.active?.id)
        let revived = try #require(fainted.battlePartyItemEffect(.revive, on: faintedID))
        #expect(revived.pokemon.hp > 0 && revived.message == L10n.t("{pokemon|은/는} 기절에서 회복했다!",
            ["pokemon": PokemonDisplayName.name(of: revived.pokemon)]))
        L10n.with(.english) {
            #expect(fainted.battlePartyItemEffect(.revive, on: faintedID)?.message.hasSuffix("recovered from fainting!") == true)
        }
    }

    @Test func namesAreTheOfficialKoreanAndHGSSEnglishOnes() {
        #expect(drinks.map(\.0.displayName) == ["맛있는물", "미네랄사이다", "후르츠밀크"])
        L10n.with(.english) {
            #expect(drinks.map(\.0.displayName) == ["Fresh Water", "Soda Pop", "Lemonade"])
        }
    }

    @Test func anOldSaveWithoutDrinksStillOpens() throws {
        let game = try LocalGameSaveStore(url: URL(fileURLWithPath: "/dev/null"), cipher: .development)
            .decode(LocalSaveCompatibilityFixtures.plaintext).game
        for (item, _, _) in drinks { #expect(game.inventory.quantity(of: item) == 0) }
    }

    private func fixture(activeHP: Int, stock: [InventoryItem: Int] = [:], inBattle: Bool = false) throws -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 9)
        var player = try #require(game.active)
        player.serverStats = .init(catalogVersion: "local-v1", dexNumber: 1, ivs: [15, 15, 15, 15, 15, 15], nature: "hardy", values: [99, 30, 30, 30, 30, 30], captureRate: 45)
        player.hp = activeHP
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
        json["inventory"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Inventory(stacks: stock)))
        json["money"] = 10_000
        if inBattle {
            var opponent = GamePokemon(species: "Magikarp", level: 5)
            opponent.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })]
            var battle = BattleState(wild: opponent, log: "")
            battle.localRandomState = 7
            json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
