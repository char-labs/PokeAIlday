import Foundation

public enum InventoryCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case balls
    case medicine
    case pp
    case technicalMachines
    case items
    case berries
    /// Shown in the medicine pocket, as in HGSS, but used only outside battle.
    case vitamins
    /// Shown in the items pocket; held in battle (docs/specs/2026-11-30-lounge-frontier-bp.md).
    case heldItems

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .balls: L10n.t("볼")
        case .medicine: L10n.t("회복")
        case .pp: "PP"
        case .technicalMachines: "TM/HM"
        case .items, .heldItems: L10n.t("도구")
        case .berries: L10n.t("나무열매")
        case .vitamins: L10n.t("회복")
        }
    }

    /// The bag shows PP items in the recovery pocket; the shop keeps its separate PP pocket.
    /// HGSS pocket order: medicine, balls, then TMs & HMs, then berries.
    public static let battleBagPockets: [InventoryCategory] = [.medicine, .balls]
    public static let bagPockets = battleBagPockets + [.technicalMachines, .berries]
    public static let shopPockets: [InventoryCategory] = [.balls, .medicine, .pp]
}

public enum InventoryItem: String, CaseIterable, Codable, Sendable, Identifiable {
    case pokeBall
    case greatBall
    case ultraBall
    case masterBall
    case potion
    case superPotion
    case hyperPotion
    case maxPotion
    /// HGSS Full Restore (Korean 회복약): all HP and the status.
    case fullRestore
    /// HGSS vending drinks, sold at the Lounge Mart's drink cooler.
    case freshWater, sodaPop, lemonade
    case antidote
    case burnHeal
    case iceHeal
    case awakening
    case paralyzeHeal
    case fullHeal
    case revive
    case revivalHerb
    case ether
    case maxEther
    case ppUp
    case fireStone, waterStone, thunderStone, leafStone, moonStone, sunStone
    case heartScale
    case expShare
    case hpUp, protein, iron, calcium, zinc, carbos
    case focusSash, focusBand, choiceBand, choiceScarf, scopeLens, muscleBand, brightPowder, whiteHerb, powerHerb,
         toxicOrb, flameOrb, leftovers, lifeOrb, choiceSpecs, expertBelt, quickClaw, shellBell, wiseGlasses, mentalHerb
    /// Held to evolve by trade (Johto stage 3); King's Rock and Metal Coat also work in battle.
    case kingsRock, metalCoat, dragonScale, upGrade
    case cheriBerry, chestoBerry, pechaBerry, rawstBerry, aspearBerry, leppaBerry, oranBerry, lumBerry, sitrusBerry
    case tm02, tm03, tm04, tm06, tm13, tm14, tm15, tm17, tm19, tm22, tm23, tm24, tm25, tm26, tm29, tm30, tm31, tm32, tm34,
         tm35, tm36, tm38, tm40, tm44, tm48, tm50, tm52, tm59, tm61, tm68, tm71, tm73, tm75, tm79, tm80, tm81, tm90, tm91
    case hm01, hm02, hm03, hm04, hm05, hm06, hm07, hm08

    public var id: String { rawValue }

    /// Items an app without the Johto stage cannot decode; a bag holding one saves as version 3.
    static let johtoItems: Set<InventoryItem> = [.sunStone, .kingsRock, .metalCoat, .dragonScale, .upGrade]

    public var category: InventoryCategory {
        switch self {
        case .pokeBall, .greatBall, .ultraBall, .masterBall: .balls
        case .potion, .superPotion, .hyperPotion, .maxPotion, .fullRestore, .freshWater, .sodaPop, .lemonade,
             .antidote, .burnHeal, .iceHeal, .awakening, .paralyzeHeal, .fullHeal, .revive, .revivalHerb: .medicine
        case .ether, .maxEther, .ppUp: .pp
        case .fireStone, .waterStone, .thunderStone, .leafStone, .moonStone, .sunStone, .heartScale, .expShare: .items
        case .hpUp, .protein, .iron, .calcium, .zinc, .carbos: .vitamins
        case .focusSash, .focusBand, .choiceBand, .choiceScarf, .scopeLens, .muscleBand, .brightPowder, .whiteHerb,
             .powerHerb, .toxicOrb, .flameOrb, .leftovers, .lifeOrb, .choiceSpecs, .expertBelt, .quickClaw, .shellBell,
             .wiseGlasses, .mentalHerb, .kingsRock, .metalCoat, .dragonScale, .upGrade: .heldItems
        case .cheriBerry, .chestoBerry, .pechaBerry, .rawstBerry, .aspearBerry, .leppaBerry, .oranBerry, .lumBerry,
             .sitrusBerry: .berries
        case .tm02, .tm03, .tm04, .tm06, .tm13, .tm14, .tm15, .tm17, .tm19, .tm22, .tm23, .tm24,
             .tm25, .tm26, .tm29, .tm30, .tm31, .tm32, .tm34, .tm35, .tm36, .tm38, .tm40, .tm44,
             .tm48, .tm50, .tm52, .tm59, .tm61, .tm68, .tm71, .tm73, .tm75, .tm79, .tm80, .tm81,
             .tm90, .tm91,
             .hm01, .hm02, .hm03, .hm04, .hm05, .hm06, .hm07, .hm08: .technicalMachines
        }
    }

    public var bagPocket: InventoryCategory {
        switch category {
        case .pp, .vitamins: .medicine
        case .heldItems: .items
        default: category
        }
    }

    /// The battle engine's item id (`choiceBand` → `choice-band`), as `GamePokemon.heldItem` stores it.
    public var heldID: String {
        rawValue.reduce(into: "") { id, character in
            id += character.isUppercase ? "-" + character.lowercased() : String(character)
        }
    }

    /// The HGSS item name, a TM by its number only ("기술머신29", "TM29"), as the original shop slots show it.
    public var itemName: String {
        guard technicalMachineMoveID != nil else { return displayName }
        return GameText.isTranslated() ? rawValue.uppercased() : koreanName
    }

    /// The Korean name, or the HGSS item name in a translated language.
    public var displayName: String {
        if let id = technicalMachineMoveID {
            return "\(rawValue.uppercased()) \(MoveDisplayName.name(for: "", moveId: id))"
        }
        return GameText.isTranslated() ? GameText.item(rawValue)?.name ?? koreanName : koreanName
    }

    // The battle move catalog covers the local learnset. TM metadata also covers moves outside it.
    private var technicalMachine: (moveID: Int, type: String)? {
        switch self {
        case .tm02: (337, "dragon")
        case .tm03: (352, "water")
        case .tm04: (347, "psychic")
        case .tm06: (92, "poison")
        case .tm13: (58, "ice")
        case .tm14: (59, "ice")
        case .tm15: (63, "normal")
        case .tm17: (182, "normal")
        case .tm19: (202, "grass")
        case .tm22: (76, "grass")
        case .tm23: (231, "steel")
        case .tm24: (85, "electric")
        case .tm25: (87, "electric")
        case .tm26: (89, "ground")
        case .tm29: (94, "psychic")
        case .tm30: (247, "ghost")
        case .tm31: (280, "fighting")
        case .tm32: (104, "normal")
        case .tm34: (351, "electric")
        case .tm35: (53, "fire")
        case .tm36: (188, "poison")
        case .tm38: (126, "fire")
        case .tm40: (332, "flying")
        case .tm44: (156, "psychic")
        case .tm48: (285, "psychic")
        case .tm50: (315, "fire")
        case .tm52: (411, "fighting")
        case .tm59: (406, "dragon")
        case .tm61: (261, "fire")
        case .tm68: (416, "normal")
        case .tm71: (444, "rock")
        case .tm73: (86, "electric")
        case .tm75: (14, "normal")
        case .tm79: (399, "dark")
        case .tm80: (157, "rock")
        case .tm81: (404, "bug")
        case .tm90: (164, "normal")
        case .tm91: (430, "steel")
        case .hm01: (15, "normal")
        case .hm02: (19, "flying")
        case .hm03: (57, "water")
        case .hm04: (70, "normal")
        case .hm05: (250, "water")
        case .hm06: (249, "fighting")
        case .hm07: (127, "water")
        case .hm08: (431, "normal")
        default: nil
        }
    }

    public var technicalMachineMoveID: Int? { technicalMachine?.moveID }
    public var technicalMachineType: String? { technicalMachine?.type }
    public var isHiddenMachine: Bool { rawValue.hasPrefix("hm") }

    /// The original item description for translated languages (nil for the Korean source).
    public var gameDescription: String? {
        GameText.isTranslated() ? GameText.item(rawValue)?.description : nil
    }

    private var koreanName: String {
        switch self {
        case .pokeBall: "몬스터볼"
        case .greatBall: "슈퍼볼"
        case .ultraBall: "하이퍼볼"
        case .masterBall: "마스터볼"
        case .potion: "상처약"
        case .superPotion: "좋은상처약"
        case .hyperPotion: "고급상처약"
        case .maxPotion: "풀회복약"
        case .fullRestore: "회복약"
        case .antidote: "해독제"
        case .burnHeal: "화상치료제"
        case .iceHeal: "얼음상태치료제"
        case .awakening: "잠깨는약"
        case .paralyzeHeal: "마비치료제"
        case .fullHeal: "만병통치제"
        case .revive: "기력의조각"
        case .revivalHerb: "부활초"
        case .ether: "PP에이드"
        case .maxEther: "PP회복"
        case .ppUp: "포인트업"
        case .fireStone: "불꽃의돌"
        case .waterStone: "물의돌"
        case .thunderStone: "천둥의돌"
        case .leafStone: "리프의돌"
        case .moonStone: "달의돌"
        case .sunStone: "태양의돌"
        case .heartScale: "하트비늘"
        default: LocalBattleCatalog.abilityMetadata.itemNames[heldID] ?? rawValue.uppercased()
        }
    }

    public func revivalHP(maximumHP: Int) -> Int? {
        switch self {
        case .revive: max(1, maximumHP / 2)
        case .revivalHerb: max(1, maximumHP)
        default: nil
        }
    }

    /// Vitamin stat in the app's order (HP, Atk, Def, SpA, SpD, Spe); `UseItemOnPokemon` adds 10 base points.
    public var effortStat: Int? {
        switch self {
        case .hpUp: 0
        case .protein: 1
        case .iron: 2
        case .calcium: 3
        case .zinc: 4
        case .carbos: 5
        default: nil
        }
    }

    public var healingAmount: Int? {
        switch self {
        case .potion: 20
        case .superPotion: 50
        case .hyperPotion: 200
        case .maxPotion, .fullRestore: .max
        // hp_restore_param in pret/pokeheartgold item_data.csv.
        case .freshWater: 50
        case .sodaPop: 60
        case .lemonade: 80
        default: nil
        }
    }

    public var ppRestoreAmount: Int? {
        switch self {
        case .ether: 10
        case .maxEther: .max
        default: nil
        }
    }

    public func cures(_ status: BattleStatus) -> Bool {
        switch self {
        case .antidote: status == .poison
        case .burnHeal: status == .burn
        case .iceHeal: status == .freeze
        case .awakening: status == .sleep
        case .paralyzeHeal: status == .paralysis
        case .fullHeal, .fullRestore: true
        default: false
        }
    }
}

public struct Inventory: Codable, Equatable, Sendable {
    public static let maximumQuantity = 99

    private var stacks: [InventoryItem: Int]
    /// Most recently obtained first. Saves made before this was recorded have none, and their items keep the catalog order.
    private var recentItems: [InventoryItem]

    public var isWithinLimits: Bool { stacks.values.allSatisfy { (0...Self.maximumQuantity).contains($0) } }

    /// Legacy saves predate the stack limit; migration keeps their items at the cap instead of rejecting them.
    func clampedToLimit() -> Inventory {
        Inventory(stacks: stacks.mapValues { min($0, Self.maximumQuantity) }, recentItems: recentItems)
    }

    public init(stacks: [InventoryItem: Int] = [:]) {
        self.init(stacks: stacks, recentItems: [])
    }

    private init(stacks: [InventoryItem: Int], recentItems: [InventoryItem]) {
        self.stacks = stacks.filter { $0.value > 0 }
        self.recentItems = recentItems
    }

    private enum CodingKeys: String, CodingKey { case stacks, recentItems }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(stacks: try values.decode([InventoryItem: Int].self, forKey: .stacks),
                  recentItems: try values.decodeIfPresent([InventoryItem].self, forKey: .recentItems) ?? [])
    }

    public func quantity(of item: InventoryItem) -> Int { stacks[item, default: 0] }

    var holdsJohtoItems: Bool { (Array(stacks.keys) + recentItems).contains(where: InventoryItem.johtoItems.contains) }

    public var fieldBagPockets: [InventoryCategory] {
        InventoryCategory.bagPockets + [.items] // Shown even when empty, like the other pockets.
    }

    /// Held items in a bag pocket, the most recently obtained first, then unrecorded ones in catalog order.
    public func bagItems(in pocket: InventoryCategory) -> [InventoryItem] {
        let held = InventoryItem.allCases.filter { $0.bagPocket == pocket && quantity(of: $0) > 0 }
        return recentItems.filter(held.contains) + held.filter { !recentItems.contains($0) }
    }

    /// HGSS MOVE (`MoveItemSlotInList`): the pocket's shown order becomes its recorded order, with `item` at `index`.
    mutating func moveBagItem(_ item: InventoryItem, to index: Int) -> Bool {
        var order = bagItems(in: item.bagPocket)
        guard let from = order.firstIndex(of: item) else { return false }
        order.remove(at: from)
        order.insert(item, at: min(max(index, 0), order.count))
        recentItems = order + recentItems.filter { !order.contains($0) }
        return true
    }

    @discardableResult
    public mutating func consume(_ item: InventoryItem, count: Int = 1) -> Bool {
        guard count > 0, quantity(of: item) >= count else { return false }
        let remaining = quantity(of: item) - count
        if remaining == 0 { stacks.removeValue(forKey: item) }
        else { stacks[item] = remaining }
        return true
    }

    public mutating func add(_ item: InventoryItem, count: Int = 1) {
        guard count > 0 else { return }
        stacks[item] = min(Self.maximumQuantity, quantity(of: item) + count)
        recentItems = [item] + recentItems.filter { $0 != item }
    }
}
