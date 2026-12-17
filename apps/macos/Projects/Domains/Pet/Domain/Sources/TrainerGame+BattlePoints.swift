import Foundation

/// The Battle Frontier exchange service (docs/specs/2026-11-30-lounge-frontier-bp.md).
/// Two clerks at the ends of the room, items left and TMs right, as in the DP Battle Park exchange corner
/// (pokeplatinum `unused_battle_park_exchange_service_corner`). The screen is the shop's, paid in BP, as in
/// Platinum's `MART_TYPE_FRONTIER`. Stock is the app's: left, the Kanto evolution stones, the vitamins, held battle
/// items and battle berries; right, every TM in the app. Prizes the HGSS exchange also sells keep their original
/// prices (`scr_seq_D32_022`/`_024`); the rest are priced by how sought-after they are (app rule, no original source).
/// Popular TMs outside the HGSS exchange were added on user request (2026-12-03).
public enum BattlePointCounter: String, CaseIterable, Sendable {
    case items
    case technicalMachines

    public var offers: [BattlePointOffer] {
        switch self {
        case .items:
            [.init(item: .fireStone, price: 32), .init(item: .waterStone, price: 32), .init(item: .thunderStone, price: 32),
             .init(item: .moonStone, price: 24), .init(item: .leafStone, price: 16), .init(item: .sunStone, price: 24)]
                + [InventoryItem.hpUp, .protein, .iron, .calcium, .zinc, .carbos].map { .init(item: $0, price: 1) }
                + [InventoryItem.focusSash, .focusBand, .choiceBand, .choiceScarf, .scopeLens, .muscleBand, .brightPowder,
                   .leftovers, .lifeOrb, .choiceSpecs, .expertBelt].map { .init(item: $0, price: 48) }
                + [InventoryItem.whiteHerb, .powerHerb, .quickClaw, .shellBell, .wiseGlasses, .mentalHerb]
                    .map { .init(item: $0, price: 32) }
                + [InventoryItem.metalCoat, .kingsRock].map { .init(item: $0, price: 32) }
                + [InventoryItem.dragonScale, .upGrade].map { .init(item: $0, price: 24) }
                + [InventoryItem.toxicOrb, .flameOrb].map { .init(item: $0, price: 16) }
                + [InventoryItem.sitrusBerry, .lumBerry].map { .init(item: $0, price: 4) }
                + [InventoryItem.oranBerry, .cheriBerry, .chestoBerry, .pechaBerry, .rawstBerry, .aspearBerry, .leppaBerry]
                    .map { .init(item: $0, price: 1) }
        case .technicalMachines:
            [.init(item: .tm02, price: 64), .init(item: .tm03, price: 48), .init(item: .tm04, price: 48),
             .init(item: .tm06, price: 32), .init(item: .tm13, price: 80), .init(item: .tm14, price: 64),
             .init(item: .tm15, price: 64), .init(item: .tm17, price: 48), .init(item: .tm19, price: 48),
             .init(item: .tm22, price: 48), .init(item: .tm23, price: 40), .init(item: .tm24, price: 80),
             .init(item: .tm25, price: 64), .init(item: .tm26, price: 80), .init(item: .tm29, price: 80),
             .init(item: .tm30, price: 64), .init(item: .tm31, price: 40), .init(item: .tm32, price: 32),
             .init(item: .tm34, price: 32), .init(item: .tm35, price: 80), .init(item: .tm36, price: 80),
             .init(item: .tm38, price: 64), .init(item: .tm40, price: 40), .init(item: .tm44, price: 32),
             .init(item: .tm48, price: 32), .init(item: .tm50, price: 64), .init(item: .tm52, price: 64),
             .init(item: .tm59, price: 80), .init(item: .tm61, price: 32), .init(item: .tm68, price: 64),
             .init(item: .tm71, price: 80), .init(item: .tm73, price: 32), .init(item: .tm75, price: 48),
             .init(item: .tm79, price: 48), .init(item: .tm80, price: 64), .init(item: .tm81, price: 64),
             .init(item: .tm90, price: 48), .init(item: .tm91, price: 64)]
        }
    }
}

public struct BattlePointOffer: Equatable, Sendable {
    public let item: InventoryItem
    public let price: Int
}

extension TrainerGame {
    /// FrontierData_BattlePointAction caps the balance at 9999.
    public static let maximumBattlePoints = 9_999

    public static func battlePointOffer(for item: InventoryItem) -> BattlePointOffer? {
        BattlePointCounter.allCases.lazy.flatMap(\.offers).first { $0.item == item }
    }

    /// How many the balance and the bag allow (0 in a battle or for an item the exchange does not carry).
    public func exchangeableQuantity(of item: InventoryItem) -> Int {
        guard canShop, !serverAuthority, let offer = Self.battlePointOffer(for: item) else { return 0 }
        return max(0, min(battlePoints / offer.price, Inventory.maximumQuantity - inventory.quantity(of: item)))
    }

    /// All or nothing: BP and item change together, or nothing changes.
    @discardableResult
    public mutating func exchangeBattlePoints(for item: InventoryItem, quantity: Int = 1) -> Bool {
        guard quantity >= 1, quantity <= exchangeableQuantity(of: item), let offer = Self.battlePointOffer(for: item) else { return false }
        battlePoints -= offer.price * quantity
        inventory.add(item, count: quantity)
        message = quantity == 1
            ? L10n.t("{item|을/를} 교환했습니다.", ["item": item.displayName])
            : L10n.t("{item|을/를} {quantity}개 교환했습니다.", ["item": item.displayName, "quantity": "\(quantity)"])
        return true
    }

    /// BP for a won link battle (app rule, no original source: the user asked for a mix of "Pokémon left" and
    /// "opponent strength"): 3 + survivors (up to 3) + one per 5 levels the foe's party average is above
    /// this party's (0…3). 3…9 BP.
    public static func linkBattlePoints(survivors: Int, ownLevels: [Int], foeLevels: [Int]) -> Int {
        func average(_ levels: [Int]) -> Double { levels.isEmpty ? 0 : Double(levels.reduce(0, +)) / Double(levels.count) }
        let gap = Int(((average(foeLevels) - average(ownLevels)) / 5).rounded(.down))
        return 3 + min(max(survivors, 0), 3) + min(max(gap, 0), 3)
    }

    mutating func addBattlePoints(_ points: Int) {
        battlePoints = min(max(0, battlePoints + points), Self.maximumBattlePoints)
    }
}
