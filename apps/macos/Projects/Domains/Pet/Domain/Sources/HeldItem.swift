import Foundation

public enum HeldItemRejection: Error, Equatable, Sendable {
    case unavailable, notHoldable, notInBag, notHolding, unknownItem, bagFull, notSaved
}

public extension InventoryItem {
    /// `GamePokemon.heldItem` form: the kebab-case catalog ID (`paralyzeHeal` -> `paralyze-heal`).
    var heldID: String { rawValue.map { $0.isUppercase ? "-\($0.lowercased())" : String($0) }.joined() }

    init?(heldID: String) {
        guard let item = Self.allCases.first(where: { $0.heldID == heldID }) else { return nil }
        self = item
    }

    /// HGSS item_data.csv `prevent_toss`: HMs cannot be held, TMs can.
    var isHoldable: Bool { !rawValue.hasPrefix("hm") }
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

    private func heldItemIndex(of pokemonID: UUID) -> Int? {
        guard !serverAuthority, isLocalCatalog, battle == nil else { return nil }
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
