import PetDomain
import SwiftUI

/// Using a TM/HM from the bag, as the HGSS party menu does (party_menu_items.c `PartyMenu_HandleUseTMHMonMon`):
/// the party cards show ABLE!/UNABLE!/LEARNED instead of HP, a compatible Pokémon with a free slot learns at once,
/// and one that knows four moves goes through the shared learn/forget flow (msg_0300 53/60/61/62).
struct MachineTeachingPanel: View {
    private enum Phase: Equatable { case party, learning, done }
    let item: InventoryItem
    let party: [GamePokemon]
    let canUse: Bool
    let icon: (GamePokemon) -> AnyView
    let onBack: () -> Void
    let onTeach: (UUID, Int) -> Bool
    @State private var phase: Phase = .party
    @State private var index = 0
    @State private var recipientID: UUID?
    /// One message box at a time; Enter shows the next page.
    @State private var pages: [String] = []

    private var recipient: GamePokemon? { party.first { $0.id == recipientID } }
    private var move: GameMove? { MachineLearning.move(item) }
    private var moveName: String { MoveDisplayName.name(for: "", moveId: item.technicalMachineMoveID) }
    private var prompt: String {
        canUse ? L10n.t("어느 포켓몬에게 가르칠까?") : L10n.t("호환 미리보기 · 보유한 머신으로 가르칠 수 있습니다.")
    }

    /// Bag lines before the party opens (msg_0010 59/60/61).
    static func bootMessages(_ item: InventoryItem) -> [String] {
        let move = MoveDisplayName.name(for: "", moveId: item.technicalMachineMoveID)
        return [item.isHiddenMachine ? L10n.t("비전머신을 기동했다.") : L10n.t("기술머신을 기동했다."),
                L10n.t("{move|이/가}\n기록되어 있었다.", ["move": move]),
                L10n.t("{move|을/를}\n포켓몬에게 가르치겠습니까?", ["move": move])]
    }

    static func compatibility(_ status: MachineLearningStatus) -> String {
        switch status {
        case .compatible: L10n.t("배울 수 있다!")
        case .incompatible, .unavailable: L10n.t("배울 수 없다!")
        case .alreadyKnown: L10n.t("이미 배웠다")
        }
    }

    var body: some View {
        Group {
            if phase == .learning, let pet = recipient, let move {
                MoveLearningPanel(pokemon: pet, move: move, onLearn: { learn($1) }, onLater: { phase = .party })
            } else {
                partyScreen.gameKeyboard(priority: 40, handle: handle)
            }
        }
        .frame(width: 512, height: 384, alignment: .top)
        .foregroundStyle(HGSS.ink)
    }

    private var partyScreen: some View {
        // Same as the party screen: rows end at 304 and the background runs on to the prompt bar.
        VStack(spacing: 6) {
            HGSSPartyGrid(maximum: 6, height: 328) { slot in
                if party.indices.contains(slot) {
                    let pet = party[slot]
                    Button { index == slot ? select(slot) : (index = slot) } label: {
                        HGSSPartyCard(pokemon: pet, isSelected: index == slot, isActive: false, isLead: slot == 0,
                                      compatibility: Self.compatibility(MachineLearning.status(item, for: pet))) {
                            icon(pet).frame(width: 64, height: 64)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(index == slot ? .isSelected : [])
                } else { Color.clear.frame(width: HGSS.ds(128), height: HGSS.ds(48)) }
            }
            HGSSPromptBar(text: prompt, backSelected: index == party.count && pages.isEmpty, onBack: back)
        }
        .frame(width: 512, height: 384, alignment: .top)
        // HGSS party menu window 34 (src/party_context_menu.c: x 2, y 19, 27×4 tiles, DrawFrameAndWindow2): messages
        // take a full-width two-line text window over the prompt and its CANCEL button.
        .overlay(alignment: .topLeading) {
            if let page = pages.first {
                HGSSBattleMessageBox(text: page, showsContinue: true).offset(y: 288).onTapGesture(perform: advance)
            }
        }
    }

    private func select(_ row: Int) {
        guard party.indices.contains(row) else { return }
        index = row
        guard canUse else { return }
        let pet = party[row]
        let pokemon = PokemonDisplayName.name(of: pet), moveName = moveName
        switch MachineLearning.status(item, for: pet) {
        case .compatible:
            recipientID = pet.id
            if pet.moves.count >= 4 { phase = .learning } else { learn(pet.moves.count) }
        case .alreadyKnown:
            pages = [L10n.t("{pokemon|은/는} 이미\n{move|을/를} 알고 있다!", ["pokemon": pokemon, "move": moveName])]
        case .incompatible, .unavailable:
            pages = [L10n.t("{pokemon|과/와} {move|은/는}\n맞지 않는다!", ["pokemon": pokemon, "move": moveName]), L10n.t("{move|은/는} 배울 수 없다!", ["pokemon": pokemon, "move": moveName])]
        }
    }

    /// Slot -1 is giving up in the shared flow: nothing changes and the party returns.
    private func learn(_ slot: Int) {
        guard slot >= 0, let pet = recipient, let move else { phase = .party; return }
        guard onTeach(pet.id, slot) else {
            pages = [L10n.t("기술을 가르치지 못했습니다. 가방과 포켓몬 상태를 확인해 주세요.")]
            phase = .party
            return
        }
        var after = pet.moves
        if slot < after.count { after[slot] = move } else { after.append(move) }
        pages = MoveLearningReceipt.messages(pokemon: PokemonDisplayName.name(of: pet), previous: pet.moves, current: after)
        phase = .done
    }

    /// The next page; after the last "learned" page the bag returns, as HGSS exits the party menu.
    private func advance() {
        if !pages.isEmpty { pages.removeFirst() }
        if pages.isEmpty && phase == .done { onBack() }
    }

    private func back() {
        if pages.isEmpty && phase != .done { onBack() } else { advance() }
    }

    private func handle(_ key: GameKey) -> Bool {
        if key == .help { return false }
        if !pages.isEmpty || phase == .done {
            if key == .confirm { advance() }
            // Esc closes the dialogue box only; the party screen stays until the next Esc.
            if key == .cancel || key == .back { pages = []; phase = .party }
            return true
        }
        if key == .back || key == .cancel { onBack(); return true }
        if key == .confirm { index == party.count ? onBack() : select(index) }
        else { index = GamePartyNavigation.move(key, index: index, count: party.count) }
        return true
    }
}
