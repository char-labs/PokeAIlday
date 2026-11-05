import Foundation

public struct PvpBattle: Codable, Equatable, Identifiable, Sendable {
    private struct Stock: Codable, Equatable, Sendable { let stacks: [String: Int] }
    public struct Participant: Codable, Equatable, Sendable {
        public let owner: UUID
        public let pokemon: GamePokemon
        public let submitted: Bool
    }
    public struct Event: Codable, Equatable, Sendable {
        public let kind: String
        public let side: String
        public let message: String?
        public let move: String?
        public let hpBefore: Int
        public let hpAfter: Int
        public let maxHP: Int
    }
    public let id: UUID
    public let turn: Int
    public let version: Int64
    public let status: String
    public let deadline: Date
    public let winner: UUID?
    public let seedCommit: String
    public let failureCode: String?
    public let participants: [Participant]
    public let events: [Event]
    private let stock: Stock
    public var inventory: Inventory {
        Inventory(stacks: Dictionary(uniqueKeysWithValues: stock.stacks.compactMap { key, count in
            InventoryItem(rawValue: key).map { ($0, count) }
        }))
    }
    private enum CodingKeys: String, CodingKey {
        case id, turn, version, status, deadline, winner, seedCommit, failureCode, participants, events
        case stock = "inventory"
    }
    public var isActive: Bool { status == "ACTIVE" }
}

public struct PvpAction: Codable, Equatable, Sendable {
    public let commandId: UUID
    public let turn: Int
    public let kind: String
    public let moveSlot: Int?
    public let item: String?
    public init(commandId: UUID = UUID(), turn: Int, kind: String, moveSlot: Int? = nil, item: String? = nil) {
        self.commandId = commandId; self.turn = turn; self.kind = kind; self.moveSlot = moveSlot; self.item = item
    }
}
