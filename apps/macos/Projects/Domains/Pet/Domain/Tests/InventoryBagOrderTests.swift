import Foundation
import Testing
@testable import PetDomain

struct InventoryBagOrderTests {
    @Test func allFiveStonesRequireFourBadgesAndLevel25OrHigher() throws {
        for id in ["fireStone", "waterStone", "thunderStone", "leafStone", "moonStone"] {
            let item = try #require(InventoryItem(rawValue: id))
            let offer = try #require(StoreCatalog.offer(for: item))
            #expect(!offer.isUnlocked(badgeTier: 3, petLevel: 100))
            #expect(!offer.isUnlocked(badgeTier: 4, petLevel: 24))
            #expect(offer.isUnlocked(badgeTier: 4, petLevel: 25))
            #expect(offer.isUnlocked(badgeTier: 4, petLevel: 26))
            #expect(offer.price == 4_200)
        }
    }

    @Test func evolutionStonesRoundTripInTheFieldItemsPocket() throws {
        let ids = ["fireStone", "waterStone", "thunderStone", "leafStone", "moonStone"]
        var inventory = Inventory()
        for id in ids {
            let item = try #require(InventoryItem(rawValue: id))
            #expect(item.bagPocket.rawValue == "items")
            #expect(!InventoryCategory.battleBagPockets.contains(item.bagPocket))
            inventory.add(item)
        }
        let restored = try JSONDecoder().decode(Inventory.self, from: JSONEncoder().encode(inventory))
        let pocket = try #require(InventoryCategory(rawValue: "items"))
        #expect(Inventory().fieldBagPockets == InventoryCategory.bagPockets + [pocket]) // Shown empty like the other pockets.
        #expect(restored.fieldBagPockets == InventoryCategory.bagPockets + [pocket])
        #expect(restored.bagItems(in: pocket).map(\.rawValue) == Array(ids.reversed()))
        #expect(restored.bagItems(in: pocket).allSatisfy { restored.quantity(of: $0) == 1 })
        #expect(L10n.with(.english) { restored.bagItems(in: pocket).last?.displayName } == "Fire Stone")
    }

    @Test func theBagShowsPPItemsInTheRecoveryPocket() {
        let inventory = Inventory(stacks: [.pokeBall: 1, .potion: 1, .ether: 1, .ppUp: 1])
        #expect(InventoryCategory.bagPockets == [.medicine, .balls, .technicalMachines, .berries])
        #expect(Set(inventory.bagItems(in: .medicine)) == [.potion, .ether, .ppUp])
        #expect(inventory.bagItems(in: .balls) == [.pokeBall])
        #expect(inventory.bagItems(in: .technicalMachines).isEmpty)
        #expect(InventoryCategory.shopPockets == [.balls, .medicine, .pp])
    }

    /// HGSS pockets: vitamins in Medicine (field only), held items in Items, berries in Berries; the battle bag
    /// shows none of them. Names come from the battle catalog, ids match the battle engine's.
    @Test func exchangePrizesLandInTheirHGSSPockets() throws {
        let inventory = Inventory(stacks: [.protein: 1, .focusSash: 1, .sitrusBerry: 1, .potion: 1])
        #expect(Set(inventory.bagItems(in: .medicine)) == [.protein, .potion])
        #expect(inventory.bagItems(in: .items) == [.focusSash])
        #expect(inventory.bagItems(in: .berries) == [.sitrusBerry])
        #expect(InventoryItem.choiceBand.heldID == "choice-band")
        #expect(InventoryItem.sitrusBerry.heldID == "sitrus-berry")
        #expect(InventoryItem.focusSash.displayName == "기합의띠")
        #expect(InventoryItem.toxicOrb.displayName == "맹독구슬")
        #expect(L10n.with(.english) { InventoryItem.quickClaw.displayName } == "Quick Claw")
        for item in InventoryItem.allCases where [.vitamins, .heldItems, .berries].contains(item.category) {
            #expect(item.displayName != item.rawValue.uppercased(), "\(item) has no name")
        }
        let restored = try JSONDecoder().decode(Inventory.self, from: JSONEncoder().encode(inventory))
        #expect(restored == inventory)
    }

    @Test func theMostRecentlyObtainedItemComesFirst() {
        var inventory = Inventory(stacks: [.potion: 1, .ether: 1])
        #expect(inventory.bagItems(in: .medicine) == [.potion, .ether])
        inventory.add(.superPotion)
        #expect(inventory.bagItems(in: .medicine) == [.superPotion, .potion, .ether])
        inventory.add(.ether)
        #expect(inventory.bagItems(in: .medicine) == [.ether, .superPotion, .potion])
        inventory.add(.pokeBall)
        #expect(inventory.bagItems(in: .medicine) == [.ether, .superPotion, .potion])
    }

    @Test func anItemUsedUpAndObtainedAgainReturnsToTheTop() {
        var inventory = Inventory(stacks: [.potion: 1, .antidote: 1])
        inventory.add(.antidote)
        inventory.add(.potion)
        let used = inventory.consume(.potion, count: 2)
        #expect(used)
        #expect(inventory.bagItems(in: .medicine) == [.antidote])
        inventory.add(.potion)
        #expect(inventory.bagItems(in: .medicine) == [.potion, .antidote])
    }

    @Test func theOrderSurvivesSavingAndClamping() throws {
        var inventory = Inventory(stacks: [.potion: 1, .ether: 1])
        inventory.add(.ether)
        let restored = try JSONDecoder().decode(Inventory.self, from: JSONEncoder().encode(inventory))
        #expect(restored == inventory)
        #expect(restored.bagItems(in: .medicine) == [.ether, .potion])
        #expect(restored.clampedToLimit().bagItems(in: .medicine) == [.ether, .potion])
    }

    @Test func aSaveWithoutRecordedOrderFallsBackToTheCatalogOrder() throws {
        let legacy = Data(#"{"stacks":["ether",1,"potion",2]}"#.utf8)
        let inventory = try JSONDecoder().decode(Inventory.self, from: legacy)
        #expect(inventory.bagItems(in: .medicine) == [.potion, .ether])
        #expect(inventory.quantity(of: .potion) == 2)
    }

    /// HGSS MOVE (`MoveItemSlotInList`): the item leaves its slot and is inserted at the chosen one; other pockets keep their order.
    @Test func movingAnItemReordersOnlyItsPocketAndIsSaved() throws {
        var game = TrainerGame()
        game.inventory = Inventory()
        for item in [InventoryItem.potion, .antidote, .burnHeal, .pokeBall, .greatBall] { game.inventory.add(item) }
        #expect(game.inventory.bagItems(in: .medicine) == [.burnHeal, .antidote, .potion])
        #expect(game.moveBagItem(.potion, to: 0) == nil)
        #expect(game.inventory.bagItems(in: .medicine) == [.potion, .burnHeal, .antidote])
        #expect(game.moveBagItem(.potion, to: 2) == nil)
        #expect(game.inventory.bagItems(in: .medicine) == [.burnHeal, .antidote, .potion])
        #expect(game.inventory.bagItems(in: .balls) == [.greatBall, .pokeBall])
        let restored = try JSONDecoder().decode(Inventory.self, from: JSONEncoder().encode(game.inventory))
        #expect(restored.bagItems(in: .medicine) == [.burnHeal, .antidote, .potion])
        #expect(game.moveBagItem(.ether, to: 0) == .notInBag)
    }

    /// HGSS TRASH (`Pocket_TakeItem`): the chosen count leaves the bag; TMs/HMs, the Exp. Share (2026-12-06 user
    /// decision: it is given once) and missing counts are refused.
    @Test func tossingTakesTheChosenCount() {
        var game = TrainerGame()
        game.inventory = Inventory(stacks: [.potion: 5, .tm02: 1, .expShare: 1])
        #expect(game.tossItem(.potion, count: 3) == nil)
        #expect(game.inventory.quantity(of: .potion) == 2)
        #expect(game.tossItem(.potion, count: 3) == .notInBag)
        #expect(game.tossItem(.potion, count: 2) == nil)
        #expect(game.inventory.quantity(of: .potion) == 0)
        #expect(game.tossItem(.tm02, count: 1) == .unavailable)
        #expect(game.inventory.quantity(of: .tm02) == 1)
        #expect(game.tossItem(.expShare, count: 1) == .unavailable)
        #expect(game.inventory.quantity(of: .expShare) == 1)
    }
}
