import Testing
@testable import PetDomain

struct PPShopPolicyTests {
    @Test func affordablePPRecoveryKeepsStableInventoryIDs() {
        #expect(InventoryItem.ether.rawValue == "ether")
        #expect(InventoryItem.ether.displayName == "PP에이드")
        #expect(InventoryItem.maxEther.displayName == "PP회복")
        #expect(StoreCatalog.offer(for: .ether)?.price == 200)
        #expect(StoreCatalog.offer(for: .maxEther)?.price == 500)
        #expect(StoreCatalog.offer(for: .maxEther)?.isUnlocked(badgeTier: 0, petLevel: 5) == true)
    }
}
