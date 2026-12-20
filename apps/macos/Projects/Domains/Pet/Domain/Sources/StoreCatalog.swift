import Foundation

public struct StoreOffer: Equatable, Sendable, Identifiable {
    public let item: InventoryItem
    public let price: Int
    public let requiredBadgeTier: Int
    public let requiredPetLevel: Int
    public let usesOwnedPokemonLevel: Bool

    public var id: InventoryItem { item }

    public init(item: InventoryItem, price: Int, requiredBadgeTier: Int, requiredPetLevel: Int, usesOwnedPokemonLevel: Bool = false) {
        self.item = item
        self.price = price
        self.requiredBadgeTier = requiredBadgeTier
        self.requiredPetLevel = requiredPetLevel
        self.usesOwnedPokemonLevel = usesOwnedPokemonLevel
    }

    public func isUnlocked(badgeTier: Int, petLevel: Int) -> Bool {
        badgeTier >= requiredBadgeTier && petLevel >= requiredPetLevel
    }

    public func isUnlocked(in game: TrainerGame) -> Bool {
        let level = usesOwnedPokemonLevel ? game.highestOwnedLevel : game.active?.progression.profile.level ?? 0
        return isUnlocked(badgeTier: game.gymBadgeTier, petLevel: level)
    }
}

public enum StoreCatalog {
    public static func visibleOffers(in game: TrainerGame) -> [StoreOffer] {
        offers.filter { KantoSpecies.stoneEvolutions[$0.item] == nil || $0.isUnlocked(in: game) }
    }

    public static let offers: [StoreOffer] = [
        .init(item: .pokeBall, price: 200, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .greatBall, price: 600, requiredBadgeTier: 2, requiredPetLevel: 8),
        .init(item: .ultraBall, price: 1_200, requiredBadgeTier: 3, requiredPetLevel: 15),
        .init(item: .potion, price: 300, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .superPotion, price: 700, requiredBadgeTier: 2, requiredPetLevel: 8),
        .init(item: .hyperPotion, price: 1_200, requiredBadgeTier: 3, requiredPetLevel: 15),
        .init(item: .maxPotion, price: 2_500, requiredBadgeTier: 5, requiredPetLevel: 25),
        // HGSS scrcmd_mart.c: Full Restore from six badges, 3,000 in item_data.csv (user request 2026-12-20).
        .init(item: .fullRestore, price: 3_000, requiredBadgeTier: 6, requiredPetLevel: 25),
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
    ] + [InventoryItem.fireStone, .waterStone, .thunderStone, .leafStone, .moonStone, .sunStone].map {
        StoreOffer(item: $0, price: 4_200, requiredBadgeTier: 4, requiredPetLevel: 25, usesOwnedPokemonLevel: true)
    }

    /// The Lounge Mart's drink cooler, apart from the clerk's list. Prices are the HGSS item prices
    /// (pret/pokeheartgold e1d5a46 files/itemtool/itemdata/item_data.csv).
    public static let drinkOffers: [StoreOffer] = [
        .init(item: .freshWater, price: 200, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .sodaPop, price: 300, requiredBadgeTier: 0, requiredPetLevel: 5),
        .init(item: .lemonade, price: 350, requiredBadgeTier: 0, requiredPetLevel: 5),
    ]

    public static func offer(for item: InventoryItem) -> StoreOffer? {
        (offers + drinkOffers).first { $0.item == item }
    }
}
