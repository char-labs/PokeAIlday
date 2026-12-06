import Foundation

/// HGSS Pokémon Storage System (pret/pokeheartgold `NUM_BOXES`, `MONS_PER_BOX`): 18 boxes of 6×5 slots
/// and the last viewed box.
public struct PokemonStorage: Codable, Equatable, Sendable {
    public static let boxCount = 18
    public static let slotsPerBox = 30
    public static let columns = 6
    public static let nameLimit = 8
    /// HGSS default wallpapers in menu order: Scenery 1–3 and Etc. (the 8 unlockable ones are not offered).
    public static let wallpaperCount = 16

    public struct Box: Codable, Equatable, Sendable {
        /// nil shows the localized default name.
        public var name: String?
        /// nil keeps the HGSS default (box index % 16).
        public var wallpaper: Int?
        public var slots: [GamePokemon?]

        public init() { slots = Array(repeating: nil, count: PokemonStorage.slotsPerBox) }
        public var count: Int { slots.reduce(0) { $0 + ($1 == nil ? 0 : 1) } }
    }

    public var boxes: [Box]
    public var currentBox: Int
    /// Only newly boxed Pokémon that need healing have a deadline. Older saves omit this field.
    private var restEndsAt: [String: Date]?
    private static let restDuration: TimeInterval = 24 * 60 * 60

    public init() {
        boxes = (0..<Self.boxCount).map { _ in Box() }
        currentBox = 0
    }

    public static func defaultName(_ index: Int) -> String { L10n.t("박스 {number}", ["number": "\(index + 1)"]) }
    public func name(of index: Int) -> String { boxes[index].name ?? Self.defaultName(index) }
    public func wallpaper(of index: Int) -> Int { boxes[index].wallpaper ?? index % Self.wallpaperCount }
    public var allPokemon: [GamePokemon] { boxes.flatMap { $0.slots.compactMap { $0 } } }
    public var isFull: Bool { boxes.allSatisfy { $0.count == Self.slotsPerBox } }

    func rested(_ pet: GamePokemon, now: Date) -> GamePokemon {
        if let deadline = restEndsAt?[pet.id.uuidString], deadline > now { return pet }
        guard pet.needsHealing else { return pet }
        var rested = pet
        rested.restoreHealthAndPP()
        return rested
    }

    mutating func place(_ pet: GamePokemon, box: Int, slot: Int, now: Date) {
        boxes[box].slots[slot] = pet
        if pet.needsHealing {
            if restEndsAt == nil { restEndsAt = [:] }
            restEndsAt?[pet.id.uuidString] = now.addingTimeInterval(Self.restDuration)
        }
    }

    mutating func clearRest(for id: UUID) {
        restEndsAt?.removeValue(forKey: id.uuidString)
        if restEndsAt?.isEmpty == true { restEndsAt = nil }
    }

    /// HGSS `PCStorage_FindFirstBoxWithEmptySlot`: the given box first, then the following boxes, wrapping around.
    public func firstEmptySlot(from start: Int) -> (box: Int, slot: Int)? {
        for offset in 0..<Self.boxCount {
            let box = (start + offset) % Self.boxCount
            if let slot = boxes[box].slots.firstIndex(where: { $0 == nil }) { return (box, slot) }
        }
        return nil
    }

    /// Takes the Pokémon out of whichever box holds it.
    mutating func remove(_ id: UUID) {
        for box in boxes.indices {
            if let slot = boxes[box].slots.firstIndex(where: { $0?.id == id }) { boxes[box].slots[slot] = nil }
        }
        clearRest(for: id)
    }

    var isWellFormed: Bool {
        boxes.count == Self.boxCount && (0..<Self.boxCount).contains(currentBox)
            && boxes.allSatisfy { $0.slots.count == Self.slotsPerBox && ($0.name?.count ?? 0) <= Self.nameLimit
                && $0.wallpaper.map { (0..<Self.wallpaperCount).contains($0) } ?? true }
    }
}

public enum StorageLocation: Hashable, Sendable {
    case party(Int)
    case box(Int, Int)
}

public enum StorageRejection: Error, Equatable, Sendable {
    case inBattle, lastHealthy, boxFull, partyFull, empty, invalid, notSaved, holdsExpShare

    /// Meaning translations of the HGSS box messages (msg_0025).
    public var message: String {
        switch self {
        case .inBattle: L10n.t("배틀 중에는 PC를 쓸 수 없어요.")
        case .lastHealthy: L10n.t("마지막 포켓몬이에요!")
        case .boxFull: L10n.t("박스가 가득 찼어요.")
        case .partyFull: L10n.t("파티가 가득 찼어요.")
        case .empty, .invalid: L10n.t("포켓몬을 선택해 주세요.")
        case .notSaved: L10n.t("모험을 저장하지 못해 바꾸지 않았어요.")
        // Like HGSS "Please remove the Mail." (msg_0025): the save's one Exp. Share never leaves with a Pokémon.
        case .holdsExpShare: L10n.t("학습장치를 지니고 있어서 놓아줄 수 없어요.")
        }
    }
}
