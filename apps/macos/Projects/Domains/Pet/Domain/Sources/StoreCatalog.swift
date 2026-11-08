import Foundation

public struct StoreOffer: Equatable, Sendable, Identifiable {
    public let item: InventoryItem
    public let price: Int
    public let requiredBadgeTier: Int
    public let requiredPetLevel: Int

    public var id: InventoryItem { item }

    public init(item: InventoryItem, price: Int, requiredBadgeTier: Int, requiredPetLevel: Int) {
        self.item = item
        self.price = price
        self.requiredBadgeTier = requiredBadgeTier
        self.requiredPetLevel = requiredPetLevel
    }

    public func isUnlocked(badgeTier: Int, petLevel: Int) -> Bool {
        badgeTier >= requiredBadgeTier && petLevel >= requiredPetLevel
    }
}

public enum StoreCatalog {
    public static let offers: [StoreOffer] = [
        .init(item: .pokeBall, price: 200, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .greatBall, price: 600, requiredBadgeTier: 2, requiredPetLevel: 8),
        .init(item: .ultraBall, price: 1_200, requiredBadgeTier: 3, requiredPetLevel: 15),
        .init(item: .potion, price: 300, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .superPotion, price: 700, requiredBadgeTier: 2, requiredPetLevel: 8),
        .init(item: .hyperPotion, price: 1_200, requiredBadgeTier: 3, requiredPetLevel: 15),
        .init(item: .maxPotion, price: 2_500, requiredBadgeTier: 5, requiredPetLevel: 25),
        .init(item: .antidote, price: 100, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .burnHeal, price: 250, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .iceHeal, price: 250, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .awakening, price: 250, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .paralyzeHeal, price: 200, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .fullHeal, price: 600, requiredBadgeTier: 2, requiredPetLevel: 10),
        .init(item: .revive, price: 1_500, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .revivalHerb, price: 2_800, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .ether, price: 200, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .maxEther, price: 500, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .ppUp, price: 9_800, requiredBadgeTier: 3, requiredPetLevel: 15),
    ]

    public static func offer(for item: InventoryItem) -> StoreOffer? {
        offers.first { $0.item == item }
    }
}
