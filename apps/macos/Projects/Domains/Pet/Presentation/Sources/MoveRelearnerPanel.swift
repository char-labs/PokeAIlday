import PetDomain
import SwiftUI

/// Heart Scale move relearner (spec 2026-11-26): party → remembered move with the overlay 68 details
/// (type, category, power, accuracy, PP, description) → the shared HGSS learn/forget flow.
struct MoveRelearnerPanel: View {
    private enum Phase: Equatable { case party, moves, learning, done }
    let party: [GamePokemon]
    let scales: Int
    let relearnable: (UUID) -> [GameMove]
    let icon: (GamePokemon) -> AnyView
    let onBack: () -> Void
    let onRelearn: (Int, UUID, Int) -> Bool
    @State private var phase: Phase = .party
    @State private var index = 0
    @State private var recipientID: UUID?
    @State private var nothingToRemember = false
    @State private var failed = false
    @State private var learned: String?

    private var recipient: GamePokemon? { party.first { $0.id == recipientID } }
    private var moves: [GameMove] { recipientID.map(relearnable) ?? [] }
    private var labels: [String] {
        phase == .party ? party.map { PokemonDisplayName.name(of: $0) } : moves.map(MoveDisplayName.name(for:))
    }
    private var prompt: String {
        if failed { return L10n.t("기술을 떠올리지 못했어요. 하트비늘과 포켓몬은 그대로예요.") }
        if let learned { return learned }
        if nothingToRemember { return L10n.t("미안하구나... 그 포켓몬이 떠올릴 수 있는 기술은 없는 것 같구나.") }
        return phase == .party ? L10n.t("어느 포켓몬에게 기술을 떠올리게 할까?")
            : L10n.t("{pokemon|은/는} 어느 기술을 떠올릴까?", ["pokemon": recipient.map { PokemonDisplayName.name(of: $0) } ?? ""])
    }

    var body: some View {
        if phase == .learning, let pet = recipient, moves.indices.contains(index) {
            MoveLearningPanel(pokemon: pet, move: moves[index], onLearn: learn, onLater: { phase = .moves }, remembering: true)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    HGSSResourceSprite(name: InventoryItem.heartScale.hgssSpriteName, size: HGSS.ds(32))
                    Text(InventoryItem.heartScale.displayName).hgssDialogue()
                    Spacer()
                    Text("×\(scales)").hgssDialogue()
                }
                .padding(.horizontal, 12)
                .frame(height: 68)
                .background(Color(red: 0.77, green: 0.87, blue: 0.84), in: HGSSFrame())
                Text(prompt)
                    .hgssDialogue(compact: true).hgssFit(lines: phase == .moves ? 1 : 2, minimumScale: HGSS.Fit.tight)
                    .padding(.horizontal, 6)
                if phase == .party {
                    ForEach(party.indices, id: \.self) { row($0) }
                } else if phase == .moves {
                    HStack(alignment: .top, spacing: 8) {
                        ScrollViewReader { proxy in
                            ScrollView {
                                VStack(spacing: 4) { ForEach(moves.indices, id: \.self) { row($0).id($0) } }
                            }
                            .scrollIndicators(.hidden)
                            .onChange(of: index) { _, value in proxy.scrollTo(value) }
                        }
                        .frame(width: 232)
                        if moves.indices.contains(index) { details(moves[index]) }
                    }
                    .frame(height: 196)
                }
                Spacer(minLength: 0)
                HStack {
                    Button(phase == .done ? L10n.t("확인") : L10n.t("돌아가기"), action: back)
                        .buttonStyle(HGSSButtonStyle(selected: phase == .done))
                    Spacer()
                    if phase == .moves {
                        Button(L10n.t("떠올리기")) { select(index) }.buttonStyle(HGSSButtonStyle())
                    }
                }
            }
            .padding(12)
            .frame(width: 512, height: 384)
            .foregroundStyle(HGSS.ink)
            .background(Color(red: 0.94, green: 0.95, blue: 0.90))
            .gameKeyboard(priority: 40, handle: handle)
        }
    }

    private func row(_ row: Int) -> some View {
        let pet = phase == .party ? party[row] : nil
        return Button { if index == row || pet != nil { select(row) } else { index = row } } label: {
            HStack(spacing: 8) {
                if let pet { icon(pet).frame(width: 38, height: 32) }
                Text(labels[row]).lineLimit(1)
                Spacer(minLength: 8)
                if let pet, relearnable(pet.id).isEmpty { Text(L10n.t("떠올릴 기술 없음")).lineLimit(1) }
            }
            .hgssDialogue(compact: true).padding(.horizontal, 10)
            .frame(height: 30)
            .background(index == row ? Color(red: 0.80, green: 0.90, blue: 0.86) : .white, in: HGSSFrame())
            .overlay { HGSSFrame().strokeBorder(HGSS.ink.opacity(index == row ? 1 : 0.25), lineWidth: index == row ? 2 : 1) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(index == row ? .isSelected : [])
    }

    /// Overlay 68 detail labels (msg_0747): category, power, accuracy, PP and the move description.
    private func details(_ move: GameMove) -> some View {
        let info = MoveInformation.find(move)
        let type = info?.type ?? move.type ?? "normal"
        let category = info?.damageClass ?? move.damageClass ?? "status"
        let power = info?.power ?? move.power
        return VStack(alignment: .leading, spacing: 2) {
            Text(PokemonTypeName.name(for: type) ?? "—").hgssDialogue(ink: .white, compact: true)
                .padding(.horizontal, 6).frame(height: 24)
                .background(HGSS.typeColor(type), in: HGSSFrame(radius: 4))
            detail(L10n.t("분류"), category == "physical" ? L10n.t("물리") : category == "special" ? L10n.t("특수") : L10n.t("변화"))
            detail(L10n.t("위력"), power <= 1 ? "—" : String(power))
            detail(L10n.t("명중"), info?.accuracy.map(String.init) ?? "—")
            detail("PP", "\(move.maxPP)")
            Text(info?.localizedDescription ?? "").hgssDialogue(compact: true)
                .hgssFit(lines: 3, minimumScale: HGSS.Fit.tight)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white, in: HGSSFrame())
        .overlay { HGSSFrame().strokeBorder(HGSS.ink.opacity(0.25), lineWidth: 1) }
    }

    private func detail(_ title: String, _ value: String) -> some View {
        HStack { Text(title); Spacer(); Text(value) }.hgssDialogue(compact: true)
    }

    private func select(_ row: Int) {
        failed = false; nothingToRemember = false
        switch phase {
        case .party:
            guard party.indices.contains(row) else { return }
            index = row
            guard !relearnable(party[row].id).isEmpty else { nothingToRemember = true; return }
            recipientID = party[row].id
            phase = .moves; index = 0
        case .moves:
            guard moves.indices.contains(row) else { return }
            index = row; phase = .learning
        default: break
        }
    }

    private func learn(_ moveID: Int, _ slot: Int) {
        // Giving up in the shared flow (slot -1) costs nothing and returns to the list.
        guard slot >= 0 else { phase = .moves; return }
        guard let pet = recipient else { return }
        let name = moves.first { $0.moveId == moveID }.map(MoveDisplayName.name(for:)) ?? ""
        guard onRelearn(moveID, pet.id, slot) else { failed = true; phase = .moves; return }
        learned = L10n.t("{pokemon|은/는} 잊고 있던 {move|을/를} 떠올렸다!", ["pokemon": PokemonDisplayName.name(of: pet), "move": name])
        phase = .done
    }

    private func back() {
        failed = false; nothingToRemember = false
        switch phase {
        case .party, .done: onBack()
        case .moves, .learning: phase = .party; index = party.firstIndex { $0.id == recipientID } ?? 0
        }
    }

    private func handle(_ key: GameKey) -> Bool {
        if key == .help { return false }
        if key == .back || key == .cancel { back(); return true }
        switch phase {
        case .party, .moves:
            if key == .confirm { select(index) }
            else { index = GameListNavigation.move(key, index: index, selectable: Array(labels.indices)) }
        case .done: if key == .confirm { back() }
        case .learning: break
        }
        return true
    }
}
