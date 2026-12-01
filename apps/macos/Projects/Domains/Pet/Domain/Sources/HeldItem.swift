import Foundation

public enum HeldItemRejection: Error, Equatable, Sendable {
    case unavailable, notHoldable, notInBag, notHolding, unknownItem, bagFull, notSaved
}

public extension InventoryItem {
    init?(heldID: String) {
        guard let item = Self.allCases.first(where: { $0.heldID == heldID }) else { return nil }
        self = item
    }

    /// HGSS item_data.csv `prevent_toss`: HMs cannot be held, TMs can.
    var isHoldable: Bool { !isHiddenMachine }
}

public extension TrainerGame {
    /// HGSS party GIVE (src/party_menu.c): an item already held goes back to the bag in the same change.
    @discardableResult
    mutating func giveItem(_ item: InventoryItem, to pokemonID: UUID) -> HeldItemRejection? {
        guard let index = heldItemIndex(of: pokemonID) else { return .unavailable }
        guard item.isHoldable else { return .notHoldable }
        var bag = inventory
        guard bag.consume(item) else { return .notInBag }
        if let held = pokemon[index].heldItem, let rejection = Self.returnHeldItem(held, to: &bag) { return rejection }
        inventory = bag
        pokemon[index].heldItem = item.heldID
        return nil
    }

    /// HGSS party TAKE (src/party_menu_list_items.c).
    @discardableResult
    mutating func takeItem(from pokemonID: UUID) -> HeldItemRejection? {
        guard let index = heldItemIndex(of: pokemonID) else { return .unavailable }
        guard let held = pokemon[index].heldItem else { return .notHolding }
        var bag = inventory
        if let rejection = Self.returnHeldItem(held, to: &bag) { return rejection }
        inventory = bag
        pokemon[index].heldItem = nil
        return nil
    }

    /// HGSS bag TRASH (`BagApp_PrepareContextMenu`): not offered in the TM/HM pocket.
    @discardableResult
    mutating func tossItem(_ item: InventoryItem, count: Int) -> HeldItemRejection? {
        guard canEditBag, item.bagPocket != .technicalMachines else { return .unavailable }
        return inventory.consume(item, count: count) ? nil : .notInBag
    }

    /// HGSS bag MOVE: not offered in the TM/HM and berry pockets.
    @discardableResult
    mutating func moveBagItem(_ item: InventoryItem, to index: Int) -> HeldItemRejection? {
        guard canEditBag, ![.technicalMachines, .berries].contains(item.bagPocket) else { return .unavailable }
        return inventory.moveBagItem(item, to: index) ? nil : .notInBag
    }

    private var canEditBag: Bool { !serverAuthority && battle == nil }

    /// A traded Pokémon the other Mac has not saved yet may still go back through `undoTrade`, item and all.
    private func heldItemIndex(of pokemonID: UUID) -> Int? {
        guard !serverAuthority, isLocalCatalog, battle == nil, unsettledTrade?.receivedID != pokemonID else { return nil }
        return pokemon.firstIndex { $0.id == pokemonID }
    }

    /// Battles can leave a held item the bag has no entry for (Pickup, Thief); it stays with the Pokémon.
    private static func returnHeldItem(_ heldID: String, to bag: inout Inventory) -> HeldItemRejection? {
        guard let item = InventoryItem(heldID: heldID) else { return .unknownItem }
        guard bag.quantity(of: item) < Inventory.maximumQuantity else { return .bagFull }
        bag.add(item)
        return nil
    }
}
