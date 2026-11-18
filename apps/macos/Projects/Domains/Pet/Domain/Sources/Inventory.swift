import Foundation

public enum InventoryCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case balls
    case medicine
    case pp

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .balls: L10n.t("볼")
        case .medicine: L10n.t("회복")
        case .pp: "PP"
        }
    }

    /// The bag shows PP items in the recovery pocket; the shop keeps its separate PP pocket.
    public static let bagPockets: [InventoryCategory] = [.balls, .medicine]
}

public enum InventoryItem: String, CaseIterable, Codable, Sendable, Identifiable {
    case pokeBall
    case greatBall
    case ultraBall
    case potion
    case superPotion
    case hyperPotion
    case maxPotion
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

    public var id: String { rawValue }

    public var category: InventoryCategory {
        switch self {
        case .pokeBall, .greatBall, .ultraBall: .balls
        case .potion, .superPotion, .hyperPotion, .maxPotion,
             .antidote, .burnHeal, .iceHeal, .awakening, .paralyzeHeal, .fullHeal, .revive, .revivalHerb: .medicine
        case .ether, .maxEther, .ppUp: .pp
        }
    }

    public var bagPocket: InventoryCategory { category == .pp ? .medicine : category }

    /// The Korean name, or the HGSS item name in a translated language.
    public var displayName: String {
        GameText.isTranslated() ? GameText.item(rawValue)?.name ?? koreanName : koreanName
    }

    /// The original item description for translated languages (nil for the Korean source).
    public var gameDescription: String? {
        GameText.isTranslated() ? GameText.item(rawValue)?.description : nil
    }

    private var koreanName: String {
        switch self {
        case .pokeBall: "몬스터볼"
        case .greatBall: "슈퍼볼"
        case .ultraBall: "하이퍼볼"
        case .potion: "상처약"
        case .superPotion: "좋은상처약"
        case .hyperPotion: "고급상처약"
        case .maxPotion: "풀회복약"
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
        }
    }

    public func revivalHP(maximumHP: Int) -> Int? {
        switch self {
        case .revive: max(1, maximumHP / 2)
        case .revivalHerb: max(1, maximumHP)
        default: nil
        }
    }

    public var healingAmount: Int? {
        switch self {
        case .potion: 20
        case .superPotion: 50
        case .hyperPotion: 200
        case .maxPotion: .max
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
        case .fullHeal: true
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

    /// Held items in a bag pocket, the most recently obtained first, then unrecorded ones in catalog order.
    public func bagItems(in pocket: InventoryCategory) -> [InventoryItem] {
        let held = InventoryItem.allCases.filter { $0.bagPocket == pocket && quantity(of: $0) > 0 }
        return recentItems.filter(held.contains) + held.filter { !recentItems.contains($0) }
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
