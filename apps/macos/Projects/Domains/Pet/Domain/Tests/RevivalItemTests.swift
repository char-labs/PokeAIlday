import Foundation
import Testing
@testable import PetDomain

struct RevivalItemTests {
    @Test func pricesPurchaseAndOldSaveInventoryRoundTrip() throws {
        for (item, price) in [(InventoryItem.revive, 1_500), (.revivalHerb, 2_800)] {
            var game = try fixture(activeHP: 0)
            #expect(game.inventory.quantity(of: item) == 0)
            #expect(StoreCatalog.offer(for: item)?.price == price)
            game.performLocalCommand(.purchase(item, quantity: 1))
            #expect(game.money == 10_000 - price)
            #expect(game.inventory.quantity(of: item) == 1)
            let saved = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
            #expect(saved == game)
        }
    }

    @Test func reviveRoundsDownAndHerbFullyRestoresWithoutChangingPP() throws {
        for (item, expected) in [(InventoryItem.revive, 49), (.revivalHerb, 99)] {
            var game = try fixture(activeHP: 0, stock: [item: 1])
            let beforeMoves = game.active?.moves
            game.performLocalCommand(.useItem(item, on: nil, moveSlot: nil))
            #expect(game.active?.hp == expected)
            #expect(game.active?.status == nil)
            #expect(game.active?.moves == beforeMoves)
            #expect(game.inventory.quantity(of: item) == 0)
            let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
            #expect(restored == game)
        }
        var one = try fixture(activeHP: 0, maximumHP: 1, stock: [.revive: 1])
        one.performLocalCommand(.useItem(.revive, on: nil, moveSlot: nil))
        #expect(one.active?.hp == 1)
    }

    /// HGSS party menu result lines (msg_0300 65–72, 92), checked in the original English.
    @Test func fieldUseShowsTheOriginalResultLineForEachItem() throws {
        let cases: [(InventoryItem, Int, BattleStatus?, String)] = [
            (.potion, 50, nil, "BULBASAUR’s HP was restored by 20 point(s)."),
            (.potion, 90, .burn, "BULBASAUR’s HP was restored by 9 point(s)."),
            (.revive, 0, nil, "BULBASAUR regained health."),
            (.antidote, 50, .poison, "BULBASAUR was cured of its poisoning."),
            (.paralyzeHeal, 50, .paralysis, "BULBASAUR was cured of paralysis."),
            (.burnHeal, 50, .burn, "BULBASAUR’s burn was healed."),
            (.iceHeal, 50, .freeze, "BULBASAUR was thawed out."),
            (.awakening, 50, .sleep, "BULBASAUR woke up."),
            (.fullHeal, 50, .paralysis, "BULBASAUR became healthy."),
        ]
        try L10n.with(.english) {
            for (item, hp, status, line) in cases {
                var game = try fixture(activeHP: hp, stock: [item: 1])
                game.pokemon[0].status = status
                game.performLocalCommand(.useItem(item, on: nil, moveSlot: nil))
                #expect(game.inventory.quantity(of: item) == 0)
                #expect(game.message == line)
            }
        }
    }

    /// Full Restore (HGSS item_data.csv: 3,000; scrcmd_mart.c: sold from six badges) restores all HP and cures
    /// the status, so it also works at full HP on a Pokémon with a status (user request 2026-12-20).
    @Test func fullRestoreHealsHPAndStatusAndIsSoldFromSixBadges() throws {
        let offer = try #require(StoreCatalog.offer(for: .fullRestore))
        #expect(offer.price == 3_000 && offer.requiredBadgeTier == 6)
        #expect(L10n.with(.korean) { InventoryItem.fullRestore.displayName } == "회복약")
        #expect(L10n.with(.korean) { InventoryItem.maxPotion.displayName } == "풀회복약")
        try L10n.with(.english) {
            #expect(InventoryItem.fullRestore.displayName == "Full Restore")
            var hurt = try fixture(activeHP: 50, stock: [.fullRestore: 2])
            hurt.pokemon[0].status = .poison
            hurt.performLocalCommand(.useItem(.fullRestore, on: nil, moveSlot: nil))
            #expect(hurt.active?.hp == 99 && hurt.active?.status == nil)
            #expect(hurt.message == "BULBASAUR’s HP was restored by 49 point(s).")
            #expect(hurt.active?.localRecoveryReason(.fullRestore) != nil) // Full HP, no status: no effect.

            var burned = try fixture(activeHP: 99, stock: [.fullRestore: 1])
            burned.pokemon[0].status = .burn
            #expect(burned.active?.localRecoveryReason(.fullRestore) == nil)
            burned.performLocalCommand(.useItem(.fullRestore, on: nil, moveSlot: nil))
            #expect(burned.active?.status == nil && burned.inventory.quantity(of: .fullRestore) == 0)
            #expect(burned.message == "BULBASAUR became healthy.")
        }
    }

    /// HGSS PP items work on a fainted Pokémon and on any move short of full PP, even by fewer points than they restore.
    @Test func ppItemsRestoreAFaintedPokemonsMovesByAnyMissingAmount() throws {
        var game = try fixture(activeHP: 0, stock: [.ether: 2, .ppUp: 1])
        game.pokemon[0].moves[0] = GameMove(name: "Hydro Pump", power: 120, pp: 1, maxPP: 5)
        game.pokemon[0].moves[1] = GameMove(name: "Gust", power: 40, pp: 27, maxPP: 35)
        let id = try #require(game.active?.id)
        #expect(game.active?.localRecoveryReason(.ether, moveSlot: 0) == nil)
        #expect(game.active?.localRecoveryReason(.ppUp, moveSlot: 0) == nil)
        game.performLocalCommand(.useItem(.ether, on: id, moveSlot: 0))
        game.performLocalCommand(.useItem(.ether, on: id, moveSlot: 1))
        #expect(game.pokemon[0].moves[0].pp == 5)
        #expect(game.pokemon[0].moves[1].pp == 35)
        #expect(game.inventory.quantity(of: .ether) == 0)
        #expect(game.pokemon[0].hp == 0)
    }

    @Test func livingMissingStockForeignTargetAndOrdinaryPotionCannotRevive() throws {
        for item in [InventoryItem.revive, .revivalHerb] {
            var game = try fixture(activeHP: 10, stock: [item: 2])
            #expect(game.active?.localRecoveryReason(item) == "NOT_FAINTED")
            game.performLocalCommand(.useItem(item, on: nil, moveSlot: nil))
            game.performLocalCommand(.useItem(item, on: UUID(), moveSlot: nil))
            #expect(game.active?.hp == 10 && game.inventory.quantity(of: item) == 2)
            var empty = try fixture(activeHP: 0)
            empty.performLocalCommand(.useItem(item, on: nil, moveSlot: nil))
            #expect(empty.active?.hp == 0)
        }
        var potion = try fixture(activeHP: 0, stock: [.potion: 1])
        let usedPotion = potion.useItem(.potion)
        #expect(!usedPotion)
        #expect(potion.active?.hp == 0 && potion.inventory.quantity(of: .potion) == 1)
    }

    @Test func benchRevivalConsumesExactlyOneOpponentActionAndInvalidReuseConsumesNone() throws {
        var game = try fixture(activeHP: 99, stock: [.revive: 2], inBattle: true)
        let benchID = game.pokemon[1].id
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.useItem(.revive, on: benchID, moveSlot: nil), onStep: { steps.append($0) })
        #expect(game.pokemon[1].hp == 50)
        #expect(game.active?.hp == 99)
        #expect(game.inventory.quantity(of: .revive) == 1)
        #expect(steps.filter { !$0.playerActs && $0.move?.moveId == 150 }.count == 1)
        let battle = game.battle
        steps = []
        game.performLocalCommand(.useItem(.revive, on: benchID, moveSlot: nil), onStep: { steps.append($0) })
        #expect(game.battle == battle && steps.isEmpty)
        #expect(game.inventory.quantity(of: .revive) == 1)
    }

    private func fixture(activeHP: Int, maximumHP: Int = 99, stock: [InventoryItem: Int] = [:], inBattle: Bool = false) throws -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 9)
        var player = try #require(game.active)
        player.serverStats = .init(catalogVersion: "local-v1", dexNumber: 1, ivs: [15, 15, 15, 15, 15, 15], nature: "hardy", values: [maximumHP, 30, 30, 30, 30, 30], captureRate: 45)
        player.hp = activeHP
        var bench = GamePokemon(species: "Charmander", level: 20)
        bench.serverStats = .init(catalogVersion: "local-v1", dexNumber: 4, ivs: [15, 15, 15, 15, 15, 15], nature: "hardy", values: [101, 30, 30, 30, 30, 30], captureRate: 45)
        bench.hp = 0
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player, bench]))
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
