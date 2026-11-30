import PetDomain
import SwiftUI

/// Gives one bag item to a party Pokémon. A Pokémon already holding something is asked about before the swap.
struct HeldItemPanel: View {
    private enum Phase { case party, holding, asking, done }
    let item: InventoryItem
    let party: [GamePokemon]
    /// Already chosen from the party menu; nil when the bag opened this panel.
    let recipientID: UUID?
    let icon: (GamePokemon) -> AnyView
    let onBack: () -> Void
    let onGive: (UUID) -> HeldItemRejection?
    @State private var phase: Phase = .party
    @State private var index = 0
    @State private var answersNo = false
    @State private var message = ""

    var body: some View {
        // Same as the party screen: rows end at 304 and the background runs on to the prompt bar.
        VStack(spacing: 6) {
            HGSSPartyGrid(maximum: 6, height: 328) { slot in
                if party.indices.contains(slot) {
                    Button { index == slot ? select(slot) : (index = slot) } label: {
                        HGSSPartyCard(pokemon: party[slot], isSelected: index == slot, isActive: false, isLead: slot == 0) {
                            icon(party[slot]).frame(width: 64, height: 64)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(index == slot ? .isSelected : [])
                } else { Color.clear.frame(width: HGSS.ds(128), height: HGSS.ds(48)) }
            }
            .allowsHitTesting(phase == .party)
            HGSSPromptBar(text: L10n.t("어느 포켓몬에게 지니게 할까요?"),
                          backSelected: phase == .party && index == party.count, onBack: onBack)
        }
        .frame(width: 512, height: 384, alignment: .top)
        .overlay(alignment: .topLeading) {
            if phase != .party {
                HGSSDialogueWindow(text: message, showsContinue: phase != .asking).offset(y: 288).onTapGesture(perform: advance)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if phase == .asking {
                HGSSContextMenuWindow(titles: [L10n.t("예"), L10n.t("아니요")], selectedIndex: answersNo ? 1 : 0,
                                      accessibilityLabel: message) { answer(yes: $0 == 0) }
                    .padding(.trailing, HGSS.Metrics.gap).padding(.bottom, 96 + HGSS.Metrics.gap)
            }
        }
        .foregroundStyle(HGSS.ink)
        .gameKeyboard(priority: 40, handle: handle)
        .onAppear { if let slot = party.firstIndex(where: { $0.id == recipientID }) { select(slot) } }
    }

    private func select(_ slot: Int) {
        guard party.indices.contains(slot) else { return }
        index = slot
        let pet = party[slot]
        guard pet.heldItem != nil else { give(to: pet); return }
        message = L10n.t("{pokemon|은/는} 이미\n{item|을/를} 지니고 있다.",
                         ["pokemon": PokemonDisplayName.name(of: pet), "item": pet.heldItemDisplayName ?? ""])
        phase = .holding
    }

    private func give(to pet: GamePokemon) {
        let name = PokemonDisplayName.name(of: pet), held = pet.heldItemDisplayName
        if let rejection = onGive(pet.id) {
            message = rejection.message(pokemon: name)
        } else if let held {
            message = L10n.t("{old|을/를} 가방에 넣고\n{new|을/를} 지니게 했다.", ["old": held, "new": item.displayName])
        } else {
            message = L10n.t("{pokemon}에게\n{item|을/를} 지니게 했다.", ["pokemon": name, "item": item.displayName])
        }
        phase = .done
    }

    private func answer(yes: Bool) {
        if yes, party.indices.contains(index) { give(to: party[index]) } else { onBack() }
    }

    private func advance() {
        switch phase {
        case .holding:
            message = L10n.t("지닌 도구를 바꿀까요?")
            answersNo = false
            phase = .asking
        case .done: onBack()
        case .party, .asking: break
        }
    }

    private func handle(_ key: GameKey) -> Bool {
        if key == .help { return false }
        if key == .cancel || key == .back { onBack(); return true }
        switch phase {
        case .party:
            if key == .confirm { index == party.count ? onBack() : select(index) }
            else { index = GamePartyNavigation.move(key, index: index, count: party.count) }
        case .asking:
            if key == .confirm { answer(yes: !answersNo) }
            else if key == .up || key == .down { answersNo.toggle() }
        case .holding, .done:
            if key == .confirm { advance() }
        }
        return true
    }
}

extension HeldItemRejection {
    func message(pokemon: String) -> String {
        switch self {
        case .unavailable: L10n.t("지금은 지닌 도구를 바꿀 수 없어요.")
        case .notHoldable: L10n.t("이 도구는 지니게 할 수 없어요.")
        case .notInBag: L10n.t("가방에 그 도구가 없어요.")
        case .notHolding: L10n.t("{pokemon|은/는} 아무것도 지니고 있지 않다.", ["pokemon": pokemon])
        case .unknownItem: L10n.t("이 도구는 가방에 넣을 수 없어요.")
        case .bagFull: L10n.t("가방이 가득 찼다.")
        case .notSaved: L10n.t("모험을 저장하지 못해 바꾸지 않았어요.")
        }
    }
}
