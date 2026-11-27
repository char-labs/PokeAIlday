import PetDomain
import SwiftUI

struct MachineTeachingPanel: View {
    private enum Phase: Equatable { case party, moves, confirm(Int), done }
    let item: InventoryItem
    let party: [GamePokemon]
    let canUse: Bool
    let icon: (GamePokemon) -> AnyView
    let onBack: () -> Void
    let onTeach: (UUID, Int) -> Bool
    @State private var phase: Phase = .party
    @State private var index = 0
    @State private var recipientID: UUID?
    @State private var confirms = false
    @State private var failed = false

    private var recipient: GamePokemon? { party.first { $0.id == recipientID } }
    private var moveName: String { MoveDisplayName.name(for: "", moveId: item.technicalMachineMoveID) }
    private var highlightsBack: Bool {
        switch phase {
        case .confirm: !confirms
        case .done: true
        default: index == labels.count
        }
    }
    private var labels: [String] {
        switch phase {
        case .party: party.map { PokemonDisplayName.name(of: $0) }
        case .moves: recipient?.moves.map(MoveDisplayName.name(for:)) ?? []
        default: []
        }
    }
    private var prompt: String {
        switch phase {
        case .party: return canUse ? L10n.t("가르칠 포켓몬을 선택해 주세요.") : L10n.t("호환 미리보기 · 보유한 머신으로 가르칠 수 있습니다.")
        case .moves: return L10n.t("어느 기술을 잊게 하겠습니까?")
        case .confirm(let slot):
            if let moves = recipient?.moves, moves.indices.contains(slot) {
                return L10n.t("{old|을/를} 잊고 {move|을/를} 배우겠습니까?", ["old": MoveDisplayName.name(for: moves[slot]), "move": moveName])
            }
            return L10n.t("{move|을/를} 배우겠습니까?", ["move": moveName])
        case .done: return L10n.t("{pokemon|이/가} {move|을/를} 배웠다!", ["pokemon": recipient.map { PokemonDisplayName.name(of: $0) } ?? "", "move": moveName])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                TechnicalMachineIcon(item: item).frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.rawValue.uppercased()).hgssDialogue(compact: true)
                    Text(moveName).hgssDialogue()
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .frame(height: 68)
            .background(Color(red: 0.77, green: 0.87, blue: 0.84), in: HGSSFrame())
            Text(failed ? L10n.t("기술을 가르치지 못했습니다. 가방과 포켓몬 상태를 확인해 주세요.") : prompt)
                // One line while the list is shown, so the rows and the Back button keep their place.
                .hgssDialogue(compact: true).hgssFit(lines: phase == .party || phase == .moves ? 1 : 2, minimumScale: HGSS.Fit.tight)
                .padding(.horizontal, 6)
            if phase == .party || phase == .moves {
                if labels.isEmpty {
                    Text(L10n.t("파티에 포켓몬이 없습니다.")).hgssDialogue(compact: true).padding(8)
                }
                ForEach(labels.indices, id: \.self) { row($0) }
            }
            Spacer(minLength: 0)
            HStack {
                Button(phase == .done ? L10n.t("확인") : L10n.t("돌아가기"), action: back)
                    .buttonStyle(HGSSButtonStyle(selected: highlightsBack))
                Spacer()
                if case .confirm(let slot) = phase {
                    Button(L10n.t("가르치기")) { teach(slot) }
                        .buttonStyle(HGSSButtonStyle(selected: confirms))
                }
            }
        }
        .padding(12)
        .frame(width: 512, height: 384)
        .foregroundStyle(HGSS.ink)
        .background(Color(red: 0.94, green: 0.95, blue: 0.90))
        .gameKeyboard(priority: 40, handle: handle)
    }

    private func row(_ row: Int) -> some View {
        let pet = phase == .party ? party[row] : nil
        let status = pet.map { MachineLearning.status(item, for: $0) }
        let locked = phase == .moves && recipient.map { !MachineLearning.canForget($0.moves[row]) } == true
        return Button { select(row) } label: {
            HStack(spacing: 8) {
                if let pet { icon(pet).frame(width: 38, height: 32) }
                Text(labels[row]).lineLimit(1)
                Spacer(minLength: 8)
                if let status { Text(statusLabel(status)).lineLimit(1) }
                if locked { Text(L10n.t("잊을 수 없는 비전 기술")).lineLimit(1) }
            }
            .hgssDialogue(compact: true).padding(.horizontal, 10)
            .frame(height: 30)
            .background(index == row ? Color(red: 0.80, green: 0.90, blue: 0.86) : .white, in: HGSSFrame())
            .overlay { HGSSFrame().strokeBorder(HGSS.ink.opacity(index == row ? 1 : 0.25), lineWidth: index == row ? 2 : 1) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(index == row ? .isSelected : [])
    }

    private func statusLabel(_ status: MachineLearningStatus) -> String {
        switch status {
        case .compatible: L10n.t("배울 수 있음")
        case .incompatible: L10n.t("배울 수 없음")
        case .alreadyKnown: L10n.t("이미 알고 있음")
        case .unavailable: L10n.t("호환 · 배틀 미지원")
        }
    }

    private func select(_ row: Int) {
        guard labels.indices.contains(row) else { return }
        index = row
        failed = false
        switch phase {
        case .party:
            let pet = party[row]
            guard canUse, MachineLearning.status(item, for: pet) == .compatible else { return }
            recipientID = pet.id
            phase = pet.moves.count >= 4 ? .moves : .confirm(pet.moves.count)
            index = 0
        case .moves:
            guard let pet = recipient, MachineLearning.canForget(pet.moves[row]) else { return }
            phase = .confirm(row)
            confirms = false
        default: break
        }
    }

    private func teach(_ slot: Int) {
        guard let recipientID, canUse, onTeach(recipientID, slot) else { failed = true; return }
        phase = .done
    }

    private func back() {
        failed = false
        confirms = false
        switch phase {
        case .party, .done: onBack()
        case .moves: phase = .party; index = party.firstIndex { $0.id == recipientID } ?? 0
        case .confirm(let slot):
            if recipient?.moves.count == 4 { phase = .moves; index = slot }
            else { phase = .party; index = party.firstIndex { $0.id == recipientID } ?? 0 }
        }
    }

    private func handle(_ key: GameKey) -> Bool {
        if key == .help { return false }
        if key == .back || key == .cancel { back(); return true }
        switch phase {
        case .party, .moves:
            // The row after the list is RETURN (index == labels.count).
            if key == .confirm { index == labels.count ? back() : select(index) }
            else { index = GameListNavigation.move(key, index: index, selectable: Array(0...labels.count)) }
        case .confirm(let slot):
            switch key {
            case .left, .right, .up, .down: confirms.toggle()
            case .confirm: if confirms { teach(slot) } else { back() }
            default: break
            }
        case .done: if key == .confirm { back() }
        }
        return true
    }
}
