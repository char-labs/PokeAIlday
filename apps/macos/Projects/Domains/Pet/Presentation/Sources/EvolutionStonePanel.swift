import PetDomain
import SwiftUI

/// Using an evolution stone from the bag, as the HGSS party menu does (party_context_menu.c `sub_0207D710`,
/// party_menu.c `PartyMenu_HandleUseItemOnMon`): the cards show ABLE!/UNABLE! (msg_0300 161/162) instead of HP,
/// an able Pokémon evolves at once with no further question, and an unable one gets msg_0300 102 and the bag returns.
struct EvolutionStonePanel: View {
    let item: InventoryItem
    let party: [GamePokemon]
    /// The species the stone turns this Pokémon into, or nil when it is UNABLE!.
    let target: (GamePokemon) -> KantoSpecies?
    let icon: (GamePokemon) -> AnyView
    let onBack: (UUID?) -> Void
    let onUse: (UUID, Int) -> GamePokemon?

    @State private var index = 0
    /// The Pokémon whose HGSS evolution scene is playing; the stone is used at the scene's congratulations.
    @State private var evolving: GamePokemon?
    @State private var evolvedID: UUID?
    @State private var sceneConfirmSignal = 0
    /// One message box at a time; after the last one the bag returns when `closesAfterMessage`.
    @State private var pages: [String] = []
    @State private var closesAfterMessage = false

    var body: some View {
        Group {
            if let evolving, let species = target(evolving) {
                evolutionScene(evolving, into: species)
            } else {
                partyScreen.gameKeyboard(priority: 40, handle: handle)
            }
        }
        .frame(width: 512, height: 384, alignment: .top)
        .foregroundStyle(HGSS.ink)
    }

    static func compatibility(_ target: KantoSpecies?) -> String {
        target == nil ? L10n.t("사용할 수 없다!") : L10n.t("사용할 수 있다!")
    }

    /// HGSS plays the same evolution scene for a stone as for a level-up, without letting B stop it.
    private func evolutionScene(_ pokemon: GamePokemon, into species: KantoSpecies) -> some View {
        let name = PokemonDisplayName.name(of: pokemon)
        return HGSSEvolutionScreen(
            sourceName: pokemon.name, targetName: species.name,
            messages: .init(
                evolving: L10n.t("오잉..? {pokemon}의 상태가...!", ["pokemon": name]),
                congratulations: L10n.t("축하합니다! {pokemon|으로/로} 진화했습니다!", ["pokemon": PokemonDisplayName.name(for: species.name)]),
                stopped: L10n.t("어라…? {pokemon}의 변화가 멈췄다!", ["pokemon": name])),
            shiny: pokemon.isShiny,
            confirmSignal: sceneConfirmSignal, cancelSignal: 0, allowsCancel: false,
            onCommit: { commit(pokemon, into: species) },
            onFinish: { _ in onBack(evolvedID) })
        .gameKeyboard(priority: 40) { key in
            if key == .confirm { sceneConfirmSignal += 1 }
            return true
        }
    }

    private var partyScreen: some View {
        // Same as the TM party screen: rows end at 304 and the background runs on to the prompt bar.
        VStack(spacing: 6) {
            HGSSPartyGrid(maximum: 6, height: 328) { slot in
                if party.indices.contains(slot) {
                    let pet = party[slot]
                    Button { index == slot ? select(slot) : (index = slot) } label: {
                        HGSSPartyCard(pokemon: pet, isSelected: index == slot, isActive: false, isLead: slot == 0,
                                      compatibility: Self.compatibility(target(pet))) {
                            icon(pet).frame(width: 64, height: 64)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(index == slot ? .isSelected : [])
                } else { Color.clear.frame(width: HGSS.ds(128), height: HGSS.ds(48)) }
            }
            HGSSPromptBar(text: L10n.t("어느 포켓몬에게 사용할까요?"), backSelected: index == party.count && pages.isEmpty,
                          onBack: { pages.isEmpty ? onBack(nil) : advance() })
        }
        .frame(width: 512, height: 384, alignment: .top)
        .overlay(alignment: .topLeading) {
            if let page = pages.first {
                HGSSDialogueWindow(text: page, showsContinue: true).offset(y: 288).onTapGesture(perform: advance)
            }
        }
    }

    private func select(_ row: Int) {
        guard party.indices.contains(row) else { return }
        index = row
        if target(party[row]) == nil {
            pages = [L10n.t("사용해도 효과가 없다!")]
            closesAfterMessage = true
        } else {
            evolving = party[row]
        }
    }

    /// The save is rechecked here; if it fails the scene closes before it congratulates and the stone stays.
    private func commit(_ pokemon: GamePokemon, into species: KantoSpecies) {
        guard let evolved = onUse(pokemon.id, species.dexNumber) else {
            evolving = nil
            pages = [L10n.t("진화를 저장하지 못했어요. 돌은 가방에 남아 있어요.")]
            closesAfterMessage = false
            return
        }
        evolvedID = evolved.id
    }

    private func advance() {
        if !pages.isEmpty { pages.removeFirst() }
        if pages.isEmpty && closesAfterMessage { onBack(nil) }
    }

    private func handle(_ key: GameKey) -> Bool {
        if key == .help { return false }
        if !pages.isEmpty {
            if key == .confirm || key == .cancel || key == .back { advance() }
            return true
        }
        if key == .back || key == .cancel { onBack(nil); return true }
        if key == .confirm { index == party.count ? onBack(nil) : select(index) }
        else { index = GamePartyNavigation.move(key, index: index, count: party.count) }
        return true
    }
}
