import PetDomain
import SwiftUI

struct RecoveryItemPanel<Store: TokenUsageViewState, Sprite: View>: View {
    var store: Store
    let item: InventoryItem
    @Binding var selectedPokemonID: UUID?
    let sprite: (String) -> Sprite
    let onBack: () -> Void
    let onUse: (UUID, Int?) -> Void
    @State private var moveCursor = 0
    @State private var moveSelection = false
    @State private var displayed: [GamePokemon] = []
    @State private var animating = false
    @State private var revision = UUID()
    @State private var message: String?
    /// HGSS waits for the next button or tap after "It won't have any effect." or "PP was restored.".
    @State private var onNextInput: (() -> Void)?
    /// The move the cursor left for the return button; up returns there, as in the original.
    @State private var moveBeforeReturn: Int?
    /// Target waiting for YES/NO. HGSS uses the item at once; the app asks first (2026-11-23).
    @State var pending: (id: UUID, slot: Int?)?
    @State private var confirmCursor = 0
    /// Set when a field use was sent; the result message then waits for input and returns to the bag,
    /// as HGSS does (`PartyMenu_ItemUseFunc_WaitTextPrinterThenExit`).
    @State private var usedInField = false

    var body: some View {
        Group {
            if moveSelection, store.game.battle != nil, let pet = displayed.first(where: { $0.id == selectedPokemonID }) {
                HGSSBattleRestorePPScreen(pokemon: pet, icon: sprite(pet.name), selectedIndex: moveCursor,
                    message: message ?? movePrompt, onMove: { chooseMove(pet, $0) }, onCancel: { moveSelection = false })
                    .allowsHitTesting(!animating)
            } else {
                partySelection
            }
        }
        .overlay {
            if let onNextInput { Color.clear.contentShape(Rectangle()).onTapGesture(perform: onNextInput) }
        }
        .gameKeyboard(priority: 30) { key in handle(key) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Color(red: 0.10, green: 0.22, blue: 0.23))
        .task(id: item.rawValue) {
            displayed = store.game.pokemon
            await store.loadRecoveryOptions(for: item)
        }
        .onChange(of: store.game.pokemon) { _, _ in revision = UUID() }
        .task(id: revision) { await updateDisplay() }
    }

    private var partySelection: some View {
        VStack(spacing: 12) {
            HGSSPartyGrid(maximum: 6) { slot in
                if displayed.indices.contains(slot) {
                    let pet = displayed[slot]
                    Button { choose(pet.id) } label: {
                        HGSSPartyCard(pokemon: pet, isSelected: selectedPokemonID == pet.id,
                            isActive: false, isLead: slot == 0) {
                            sprite(pet.name).frame(width: 64, height: 64)
                        }
                    }.buttonStyle(.plain)
                    .disabled(!animating && !canChoose(pet.id))
                } else { Color.clear.frame(width: 256, height: 96) }
            }
            // HGSS keeps the party on screen and opens the move list in the party menu window.
            .allowsHitTesting(!moveSelection && pending == nil)
            .overlay(alignment: menuOnLeft ? .bottomLeading : .bottomTrailing) {
                if pending != nil {
                    HGSSContextMenuWindow(titles: [L10n.t("예"), L10n.t("아니요")], selectedIndex: confirmCursor,
                        accessibilityLabel: confirmPrompt) { answer($0 == 0) }
                    .allowsHitTesting(!animating)
                    .padding(HGSS.Metrics.gap)
                } else if moveSelection, let pet = displayed.first(where: { $0.id == selectedPokemonID }) {
                    // Wider than the command window so each move fits with its remaining/maximum PP.
                    HGSSContextMenuWindow(
                        titles: pet.moves.map { "\(MoveDisplayName.name(for: $0.name))  \($0.pp)/\($0.maxPP)" } + [L10n.t("그만두기")],
                        selectedIndex: moveCursor, width: HGSS.ds(112),
                        accessibilityLabel: movePrompt) { chooseMove(pet, $0) }
                    .allowsHitTesting(!animating && onNextInput == nil)
                        .padding(HGSS.Metrics.gap)
                }
            }
            HGSSPromptBar(text: message ?? (pending != nil ? confirmPrompt : moveSelection ? movePrompt : pokemonPrompt)) {
                guard !animating else { return }
                if pending != nil { answer(false) } else if moveSelection { moveSelection = false } else { onBack() }
            }

        }
    }

    private func handle(_ key: GameKey) -> Bool {
        guard !animating else { return true }
        if let onNextInput {
            if [.confirm, .cancel, .back].contains(key) { onNextInput() }
            return true
        }
        if pending != nil {
            switch key {
            case .confirm: answer(confirmCursor == 0)
            case .cancel, .back: answer(false)
            case .up, .down: confirmCursor = 1 - confirmCursor
            default: return false
            }
            return true
        }
        // Field: "It won't have any effect." closes on the next key, which then acts as usual.
        if message != nil, store.game.battle == nil { message = nil }
        if key == .cancel || key == .back {
            if moveSelection { moveSelection = false } else { onBack() }
            return true
        }
        guard !displayed.isEmpty else { return true }
        if moveSelection, let pet = displayed.first(where: { $0.id == selectedPokemonID }) {
            let battle = store.game.battle != nil
            switch key {
            case .confirm:
                if battle && moveCursor == HGSSBattleRestorePPScreen<EmptyView>.cancelIndex { moveSelection = false }
                else { chooseMove(pet, moveCursor) }
            case .up, .down, .left, .right:
                if battle {
                    let next = HGSSBattleRestorePPScreen<EmptyView>.cursor(after: key, from: moveCursor,
                        moveCount: pet.moves.count, previous: moveBeforeReturn)
                    if next == HGSSBattleRestorePPScreen<EmptyView>.cancelIndex, moveCursor != next { moveBeforeReturn = moveCursor }
                    moveCursor = next
                } else {
                    moveCursor = GameListNavigation.move(key, index: moveCursor, selectable: Array(0...pet.moves.count))
                }
            case .number:
                moveCursor = GameListNavigation.move(key, index: moveCursor, selectable: Array(pet.moves.indices))
            default: return false
            }
        } else {
            let index = displayed.firstIndex(where: { $0.id == selectedPokemonID }) ?? 0
            if key == .confirm { choose(displayed[index].id) } else {
                switch key {
                case .up, .down, .left, .right:
                    selectedPokemonID = displayed[GameGridNavigation.move(key, index: index, count: displayed.count, selectable: displayed.indices.filter { canChoose(displayed[$0].id) })].id
                default: return false
                }
            }
        }
        return true
    }

    /// Battle uses battle_party line 7 ("Use on which Pokémon?") from the Korean Platinum ROM.
    private var pokemonPrompt: String {
        store.game.battle != nil ? L10n.t("어느 포켓몬에게 쓰겠습니까?") : L10n.t("어느 포켓몬에게 사용할까요?")
    }

    private var movePrompt: String {
        if store.game.battle != nil { return HGSSBattleRestorePPScreen<EmptyView>.prompt }
        return item == .ppUp ? L10n.t("어느 기술의 PP를 올릴까요?") : L10n.t("어느 기술을 회복할까요?")
    }

    private var confirmPrompt: String {
        let pet = pending.flatMap { p in displayed.first { $0.id == p.id } }
        return L10n.t("{pokemon}에게 {item|을/를} 사용하겠습니까?",
            ["pokemon": pet.map { PokemonDisplayName.name(of: $0) } ?? "", "item": item.displayName])
    }

    /// Like the party menu, the list opens over the other column so it never hides the chosen Pokémon.
    private var menuOnLeft: Bool { (displayed.firstIndex { $0.id == selectedPokemonID } ?? 0) % 2 == 1 }

    private func choose(_ id: UUID) {
        selectedPokemonID = id
        if item.category == .pp { moveSelection = true; moveCursor = 0; moveBeforeReturn = nil }
        else if canUse(id, nil) { ask(id, nil) }
    }

    private func chooseMove(_ pet: GamePokemon, _ index: Int) {
        moveCursor = index
        if index == pet.moves.count { moveSelection = false }
        else if !canUse(pet.id, index) {
            message = HGSSBattleRestorePPScreen<EmptyView>.noEffect
            if store.game.battle != nil { onNextInput = onBack }
        }
        else { ask(pet.id, index) }
    }

    private func ask(_ id: UUID, _ slot: Int?) {
        guard !animating else { return }
        pending = (id, slot); confirmCursor = 0; moveSelection = false; message = nil
    }

    /// NO returns to the step the target came from: the party, or the move list for PP items.
    private func answer(_ yes: Bool) {
        guard let target = pending else { return }
        pending = nil
        if target.slot != nil { moveSelection = true }
        guard yes else { return }
        if let slot = target.slot, item.ppRestoreAmount != nil, let pet = displayed.first(where: { $0.id == target.id }) {
            Task { await restorePP(pet, slot) }
        } else { apply(target.id, target.slot) }
    }

    /// The move's PP counts up one point per frame under "PP was restored.", then the item is used on the next input.
    /// The field returns to the bag afterwards; battle hands the turn back through `onUse`.
    @MainActor private func restorePP(_ pet: GamePokemon, _ slot: Int) async {
        guard !animating else { return }
        animating = true
        message = L10n.t("PP가 회복되었다.")
        let move = pet.moves[slot]
        for pp in HGSSBattleRestorePPScreen<EmptyView>.countUp(item, pp: move.pp, maxPP: move.maxPP) {
            try? await Task.sleep(for: .seconds(1.0 / 60))
            if let index = displayed.firstIndex(where: { $0.id == pet.id }) { displayed[index].moves[slot].pp = pp }
        }
        animating = false
        let inBattle = store.game.battle != nil
        onNextInput = {
            onNextInput = nil
            onUse(pet.id, slot)
            if !inBattle { onBack() }
        }
    }

    /// PP items open the move list for any Pokémon, as in HGSS; other items need a valid target.
    private func canChoose(_ id: UUID) -> Bool {
        item.category == .pp ? store.recoveryOptions?.item == item.rawValue : canUse(id, nil)
    }

    private func canUse(_ id: UUID, _ slot: Int?) -> Bool {
        guard store.recoveryOptions?.item == item.rawValue, let target = store.recoveryOptions?.targets.first(where: { $0.pokemonId == id }) else { return false }
        if let slot { return target.moves.first(where: { $0.slot == slot })?.canUse == true }
        return target.canUse
    }

    private func apply(_ id: UUID, _ slot: Int?) {
        guard !animating, canUse(id, slot) else { return }
        usedInField = store.game.battle == nil
        onUse(id, slot)
    }

    @MainActor private func updateDisplay() async {
        let target = store.game.pokemon
        guard !displayed.isEmpty else { displayed = target; return }
        let before = displayed
        let healthChanged = target.contains { pet in
            guard let old = before.first(where: { $0.id == pet.id }) else { return false }
            return old.hp != pet.hp || old.moves.map(\.pp) != pet.moves.map(\.pp)
        }
        guard healthChanged else {
            displayed = target
            // Status cures and PP Up change no HP or PP, so there is nothing to animate first.
            if usedInField { await showResult() }
            return
        }
        animating = true
        defer { animating = false }
        for tick in 0...24 {
            guard !Task.isCancelled else { return }
            displayed = target.map { pet in
                var value = pet
                if let old = before.first(where: { $0.id == pet.id }) {
                    value.hp = old.hp + Int(Double(pet.hp - old.hp) * Double(tick) / 24)
                    for slot in value.moves.indices where old.moves.indices.contains(slot) {
                        value.moves[slot].pp = old.moves[slot].pp + Int(Double(pet.moves[slot].pp - old.moves[slot].pp) * Double(tick) / 24)
                    }
                }
                return value
            }
            do { try await Task.sleep(for: .milliseconds(25)) } catch { return }
        }
        await showResult()
    }

    @MainActor private func showResult() async {
        message = store.recoveryMessage
        await store.loadRecoveryOptions(for: item)
        guard usedInField else { return }
        usedInField = false
        onNextInput = { onNextInput = nil; onBack() }
    }
}
