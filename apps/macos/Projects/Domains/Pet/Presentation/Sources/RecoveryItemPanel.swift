import PetDomain
import SwiftUI

struct RecoveryItemPanel<Store: TokenUsageViewState, Sprite: View>: View {
    @ObservedObject var store: Store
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

    var body: some View {
        VStack(spacing: 12) {
            if moveSelection, let pet = displayed.first(where: { $0.id == selectedPokemonID }) {
                Text(L10n.t("어느 기술에 사용할까요?"))
                    .font(HGSS.font(20))
                ForEach(Array(pet.moves.enumerated()), id: \.offset) { slot, move in
                    Button { moveCursor = slot; apply(pet.id, slot) } label: {
                        HStack {
                            Text(MoveDisplayName.name(for: move.name))
                            Spacer()
                            Text("PP \(move.pp)/\(move.maxPP)")
                        }.font(HGSS.font(20)).padding(8)
                    }
                    .buttonStyle(HGSSButtonStyle(selected: moveCursor == slot))
                    .disabled(!animating && !canUse(pet.id, slot))
                }
            } else {
                HGSSPartyGrid(maximum: 6) { slot in
                    if displayed.indices.contains(slot) {
                        let pet = displayed[slot]
                        Button {
                            selectedPokemonID = pet.id
                            if item.category == .pp { moveSelection = true; moveCursor = firstMove(for: pet.id) }
                            else { apply(pet.id, nil) }
                        } label: {
                            HGSSPartyCard(pokemon: pet, isSelected: selectedPokemonID == pet.id,
                                isActive: false, isLead: slot == 0) {
                                sprite(pet.name).frame(width: 64, height: 64)
                            }
                        }.buttonStyle(.plain)
                        .disabled(!animating && !canUse(pet.id, nil))
                    } else { Color.clear.frame(width: 256, height: 96) }
                }
            }
            HGSSPromptBar(text: message ?? (moveSelection ? L10n.t("어느 기술에 사용할까요?") : L10n.t("어느 포켓몬에게 사용할까요?"))) {
                guard !animating else { return }
                if moveSelection { moveSelection = false } else { onBack() }
            }

        }
        .gameKeyboard(priority: 30) { key in
            guard !animating else { return true }
            if key == .cancel || key == .back {
                if moveSelection { moveSelection = false } else { onBack() }
                return true
            }
            guard !displayed.isEmpty else { return true }
            if moveSelection, let pet = displayed.first(where: { $0.id == selectedPokemonID }) {
                if key == .confirm { apply(pet.id, moveCursor) }
                else {
                    switch key {
                    case .up, .down, .left, .right, .number:
                        moveCursor = GameListNavigation.move(key, index: moveCursor,
                            selectable: pet.moves.indices.filter { canUse(pet.id, $0) })
                    default: return false
                    }
                }
            } else {
                let index = displayed.firstIndex(where: { $0.id == selectedPokemonID }) ?? 0
                if key == .confirm {
                    let pet = displayed[index]
                    selectedPokemonID = pet.id
                    if item.category == .pp { moveSelection = true; moveCursor = firstMove(for: pet.id) }
                    else { apply(pet.id, nil) }
                } else {
                    switch key {
                    case .up, .down, .left, .right:
                        selectedPokemonID = displayed[GameGridNavigation.move(key, index: index, count: displayed.count, selectable: displayed.indices.filter { canUse(displayed[$0].id, nil) })].id
                    default: return false
                    }
                }
            }
            return true
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Color(red: 0.10, green: 0.22, blue: 0.23))
        .task(id: item.rawValue) {
            displayed = store.game.pokemon
            await store.loadRecoveryOptions(for: item)
        }
        .onChange(of: store.game.pokemon) { _, _ in revision = UUID() }
        .task(id: revision) { await updateDisplay() }
    }

    private func firstMove(for id: UUID) -> Int {
        store.recoveryOptions?.targets.first(where: { $0.pokemonId == id })?.moves.first(where: \.canUse)?.slot ?? 0
    }

    private func canUse(_ id: UUID, _ slot: Int?) -> Bool {
        guard store.recoveryOptions?.item == item.rawValue, let target = store.recoveryOptions?.targets.first(where: { $0.pokemonId == id }) else { return false }
        if let slot { return target.moves.first(where: { $0.slot == slot })?.canUse == true }
        return target.canUse
    }

    private func apply(_ id: UUID, _ slot: Int?) {
        guard !animating, canUse(id, slot) else { return }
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
        guard healthChanged else { displayed = target; return }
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
        message = store.recoveryMessage
        await store.loadRecoveryOptions(for: item)
    }
}
