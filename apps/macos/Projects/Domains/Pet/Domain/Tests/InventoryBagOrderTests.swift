import Foundation
import Testing
@testable import PetDomain

struct InventoryBagOrderTests {
    @Test func theBagShowsPPItemsInTheRecoveryPocket() {
        let inventory = Inventory(stacks: [.pokeBall: 1, .potion: 1, .ether: 1, .ppUp: 1])
        #expect(InventoryCategory.bagPockets == [.medicine, .balls, .technicalMachines])
        #expect(Set(inventory.bagItems(in: .medicine)) == [.potion, .ether, .ppUp])
        #expect(inventory.bagItems(in: .balls) == [.pokeBall])
        #expect(inventory.bagItems(in: .technicalMachines).isEmpty)
        #expect(InventoryCategory.shopPockets == [.balls, .medicine, .pp])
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
}
