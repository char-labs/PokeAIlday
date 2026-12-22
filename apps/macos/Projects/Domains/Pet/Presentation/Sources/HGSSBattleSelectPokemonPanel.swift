import AppKit
import PetDomain
import SwiftUI

/// Battle party flow after a Pokémon is chosen (BattlePartyTask_SelectPokemonScreen): Shift switches in or shows the
/// refusal until the next input, Summary and Check moves open the summary pages, return goes back to the party.
struct HGSSBattleSelectPokemonPanel<Icon: View>: View {
    let pokemon: GamePokemon
    let activeID: UUID?
    /// The active Pokémon when it cannot be switched out (`TrainerGame.playerSwitchTrapped`).
    var trappedActive: GamePokemon? = nil
    let icon: Icon
    let summarySprite: NSImage?
    /// The summary's six slots and its up/down keys walk the party, as from the party menu.
    let party: [GamePokemon]
    let menuIcon: (String) -> NSImage?
    let onSelectPokemon: (UUID) -> Void
    let onShift: () -> Void
    let onHeal: () -> Void
    let onBack: () -> Void
    @State private var cursor = 0
    @State private var lastBottom: Int?
    @State private var message: String?
    @State private var summaryPage: PartyPokemonSummaryView.SummaryPage?

    var body: some View {
        if let summaryPage {
            PartyPokemonSummaryView(pokemon: pokemon, sprite: summarySprite, isActive: pokemon.id == activeID,
                onBack: { self.summaryPage = nil }, onHeal: onHeal, onChooseActive: {}, canChooseActive: false,
                party: party, menuIcon: menuIcon, onSelectPokemon: onSelectPokemon, page: summaryPage)
        } else {
            HGSSBattleSelectPokemonScreen(pokemon: pokemon, icon: icon, selectedIndex: cursor, message: message, onSelect: select)
                .overlay { if message != nil { Color.clear.contentShape(Rectangle()).onTapGesture { message = nil } } }
                .gameKeyboard(priority: 30) { handle($0) }
        }
    }

    private func handle(_ key: GameKey) -> Bool {
        if message != nil {
            if [.confirm, .cancel, .back].contains(key) { message = nil }
            return true
        }
        switch key {
        case .confirm: select(cursor)
        case .cancel, .back: onBack()
        case .up, .down, .left, .right:
            let next = HGSSBattleSelectPokemonScreen<EmptyView>.cursor(after: key, from: cursor, previous: lastBottom)
            if cursor != 0, next == 0 { lastBottom = cursor }
            cursor = next
        default: return false
        }
        return true
    }

    private func select(_ index: Int) {
        cursor = index
        switch index {
        case 0:
            if let refusal = HGSSBattleSelectPokemonScreen<EmptyView>.cantSwitchMessage(for: pokemon, activeID: activeID,
                                                                                               trappedActive: trappedActive) {
                message = refusal
            } else {
                onShift()
            }
        case 1: summaryPage = .stats
        case 2: summaryPage = .moves
        default: onBack()
        }
    }
}
