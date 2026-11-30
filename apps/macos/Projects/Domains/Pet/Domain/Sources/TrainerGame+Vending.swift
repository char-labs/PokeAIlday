import Foundation

/// What the Lounge Mart vending machine did (docs/specs/2026-12-01-lounge-vending-machine.md).
public enum VendingOutcome: Equatable, Sendable {
    public enum Bonus: Equatable, Sendable { case none, given, bagFull }
    case notEnoughMoney
    case bagFull
    case dropped(bonus: Bonus)
    /// The app's: the money and the can were not saved, so nothing changed.
    case notSaved
}

extension TrainerGame {
    /// HGSS scr_seq_0794_T07R0106 script 3: HasEnoughMoneyImmediate, HasSpaceForItem, SubMoneyImmediate and
    /// GiveItemNoCheck, then `Random 64` for a bonus can that needs room of its own. nil for an item the machine
    /// does not sell or during a battle.
    public mutating func vend(_ item: InventoryItem, bonus: Bool = Int.random(in: 0..<64) == 0) -> VendingOutcome? {
        guard canShop, !serverAuthority, let offer = StoreCatalog.drinkOffers.first(where: { $0.item == item }) else { return nil }
        guard money >= offer.price else { return .notEnoughMoney }
        guard inventory.quantity(of: item) < Inventory.maximumQuantity else { return .bagFull }
        money -= offer.price
        inventory.add(item)
        guard bonus else { return .dropped(bonus: .none) }
        guard inventory.quantity(of: item) < Inventory.maximumQuantity else { return .dropped(bonus: .bagFull) }
        inventory.add(item)
        return .dropped(bonus: .given)
    }
}
