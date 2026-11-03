import Foundation

public enum InventoryCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case balls
    case medicine
    case pp

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .balls: "볼"
        case .medicine: "회복"
        case .pp: "PP"
        }
    }
}

public enum InventoryItem: String, CaseIterable, Codable, Sendable, Identifiable {
    case pokeBall
    case greatBall
    case ultraBall
    case potion
    case superPotion
    case hyperPotion
    case maxPotion
    case ether
    case maxEther
    case ppUp

    public var id: String { rawValue }

    public var category: InventoryCategory {
        switch self {
        case .pokeBall, .greatBall, .ultraBall: .balls
        case .potion, .superPotion, .hyperPotion, .maxPotion: .medicine
        case .ether, .maxEther, .ppUp: .pp
        }
    }

    public var displayName: String {
        switch self {
        case .pokeBall: "몬스터볼"
        case .greatBall: "슈퍼볼"
        case .ultraBall: "하이퍼볼"
        case .potion: "상처약"
        case .superPotion: "좋은상처약"
        case .hyperPotion: "고급상처약"
        case .maxPotion: "풀회복약"
        case .ether: "에테르"
        case .maxEther: "맥스에테르"
        case .ppUp: "PP에이드"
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
}

public struct Inventory: Codable, Equatable, Sendable {
    private var stacks: [InventoryItem: Int]

    public init(stacks: [InventoryItem: Int] = [:]) {
        self.stacks = stacks.filter { $0.value > 0 }
    }

    public func quantity(of item: InventoryItem) -> Int { stacks[item, default: 0] }

    public func items(in category: InventoryCategory) -> [InventoryItem] {
        InventoryItem.allCases.filter { $0.category == category && quantity(of: $0) > 0 }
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
        stacks[item, default: 0] += count
    }
}
