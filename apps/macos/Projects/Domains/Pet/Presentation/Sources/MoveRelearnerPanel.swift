import AppKit
import PetDomain
import SwiftUI

/// Heart Scale move relearner on both DS screens (spec 2026-11-26, decision C2): HGSS overlay 68 artwork.
/// Party: the HGSS party cards (dimmed when nothing can be remembered), the highlighted Pokémon on top.
/// Moves: the touch-screen list with CATEGORY/POWER/ACCURACY and the description, the Pokémon's
/// LEARNED MOVES on top. Learning a fifth move uses the shared HGSS learn/forget flow on the lower screen.
struct MoveRelearnerPanel: View {
    private enum Phase: Equatable { case party, moves, learning, done }
    private enum Control: Int, CaseIterable { case nextPage, previousPage, teach, back }
    /// Coordinates are overlay 68 window, sprite and touch positions in DS pixels (decision C2).
    private enum Layout {
        static let rows = 4
        static let rowPitch: CGFloat = 32
        static let listTop: CGFloat = 32
        static let topRowsTop: CGFloat = 40
    }
    let party: [GamePokemon]
    let scales: Int
    let relearnable: (UUID) -> [GameMove]
    let icon: (GamePokemon) -> AnyView
    var portrait: (GamePokemon) -> AnyView = { _ in AnyView(EmptyView()) }
    let onBack: () -> Void
    let onRelearn: (Int, UUID, Int) -> Bool
    @State private var phase: Phase = .party
    @State private var index = 0
    @State private var firstRow = 0
    @State private var recipientID: UUID?
    @State private var message: String?
    /// Move screen D-pad focus below the list, in screen order (ov68 cursor cells 7/8; the list's last row leads here).
    @State private var control: Control?
    /// Pages after `message` once the move is remembered (MoveLearningReceipt: forgot / And... / learned).
    @State private var receipt: [String] = []
    @Environment(\.hgssAssetBundle) private var bundle

    private var recipient: GamePokemon? { party.first { $0.id == recipientID } }
    private var moves: [GameMove] { recipientID.map(relearnable) ?? [] }
    private var shown: GamePokemon? {
        phase == .party ? (party.indices.contains(index) ? party[index] : party.last) : recipient
    }

    var body: some View {
        VStack(spacing: 0) {
            topScreen.frame(width: 512, height: 384).clipped()
            Group {
                if phase == .learning, let pet = recipient, moves.indices.contains(index) {
                    MoveLearningPanel(pokemon: pet, move: moves[index], onLearn: learn, onLater: { phase = .moves }, remembering: true)
                } else if phase == .party || (phase == .done && recipientID == nil) {
                    partyScreen.gameKeyboard(priority: 40, handle: handle)
                } else {
                    moveScreen.gameKeyboard(priority: 40, handle: handle)
                }
            }
            .frame(width: 512, height: 384).clipped()
        }
        .frame(width: 512, height: 768)
        .foregroundStyle(HGSS.ink)
    }

    // MARK: Top screen: the Pokémon and its LEARNED MOVES

    private var topScreen: some View {
        ZStack(alignment: .topLeading) {
            art("relearner-top", fallback: Color(red: 0.78, green: 0.90, blue: 0.94))
            label(L10n.t("배운 기술"), x: 8, y: 0, width: 160, height: 24)
            if let pet = shown {
                label(PokemonDisplayName.name(of: pet), x: 16, y: 40, width: 72, height: 16)
                label(L10n.t("Lv. {level}", ["level": "\(pet.progression.profile.level)"]), x: 16, y: 56, width: 72, height: 16)
                portrait(pet).frame(width: HGSS.ds(80), height: HGSS.ds(80)).offset(x: HGSS.ds(12), y: HGSS.ds(88))
                ForEach(0..<Layout.rows, id: \.self) { row in
                    let y = Layout.topRowsTop + CGFloat(row) * Layout.rowPitch
                    if pet.moves.indices.contains(row) {
                        let move = pet.moves[row]
                        typeIcon(MoveInformation.find(move)?.type ?? move.type ?? "normal").offset(x: HGSS.ds(118), y: HGSS.ds(y))
                        label(MoveDisplayName.name(for: move), x: 152, y: y, width: 96, height: 16, ink: .white)
                        label("\(move.pp)/\(move.maxPP)", x: 160, y: y + 16, width: 76, height: 16, alignment: .trailing)
                    } else {
                        label("---", x: 152, y: y, width: 96, height: 16, ink: .white)
                    }
                }
            }
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
    }

    // MARK: Bottom screen, party: the HGSS party cards

    private var partyScreen: some View {
        // Same as the party screen: rows end at 304 and the background runs on to the prompt bar.
        VStack(spacing: 6) {
            HGSSPartyGrid(maximum: 6, height: 328) { slot in
                if party.indices.contains(slot) {
                    let pet = party[slot]
                    let canRemember = !relearnable(pet.id).isEmpty
                    Button { index == slot ? select(slot) : (index = slot) } label: {
                        HGSSPartyCard(pokemon: pet, isSelected: index == slot, isActive: false, isLead: slot == 0) {
                            icon(pet).frame(width: 64, height: 64)
                        }
                        // Nothing to remember: shown dimmed, still selectable for the original "no move" line.
                        .opacity(canRemember ? 1 : 0.55)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(index == slot ? .isSelected : [])
                } else { Color.clear.frame(width: HGSS.ds(128), height: HGSS.ds(48)) }
            }
            HGSSPromptBar(text: L10n.t("어느 포켓몬에게 기술을 떠올리게 할까?"),
                          backSelected: index == party.count && message == nil, onBack: back)
        }
        .frame(width: 512, height: 384, alignment: .top)
        // Lines take the full-width HGSS party message window, like the TM party screen.
        .overlay(alignment: .topLeading) {
            if let message {
                HGSSDialogueWindow(text: message).offset(y: 288).onTapGesture { self.message = nil }
            }
        }
    }

    // MARK: Bottom screen, moves: the list, its details and RETURN / TEACH

    private var moveScreen: some View {
        ZStack(alignment: .topLeading) {
            art("relearner-bottom", fallback: Color(red: 0.77, green: 0.77, blue: 0.77))
            label(L10n.t("어느 기술을 떠올릴까?"), x: 8, y: 0, width: 240, height: 24)
            ForEach(0..<Layout.rows, id: \.self) { row in moveRow(row) }
            if moves.indices.contains(index) {
                if control == nil {
                    let y = Layout.listTop + CGFloat(index - firstRow) * Layout.rowPitch
                    art("relearner-cursor-move").frame(width: HGSS.ds(128), height: HGSS.ds(48)).offset(y: HGSS.ds(y - 8))
                        .allowsHitTesting(false)
                }
                details(moves[index])
            }
            arrow(up: false, enabled: firstRow + Layout.rows < moves.count).offset(x: 0, y: HGSS.ds(168))
            arrow(up: true, enabled: firstRow > 0).offset(x: HGSS.ds(40), y: HGSS.ds(168))
            if !moves.isEmpty {
                Button { select(index) } label: {
                    ZStack {
                        art("relearner-teach-plate")
                        Text(L10n.t("떠올리기")).hgssDialogue(compact: true).hgssFit().offset(y: HGSS.ds(4))
                    }
                    .frame(width: HGSS.ds(64), height: HGSS.ds(32))
                }
                .buttonStyle(.plain).offset(x: HGSS.ds(120), y: HGSS.ds(160))
            }
            Button(action: back) {
                Text(L10n.t("돌아가기")).hgssDialogue(compact: true).hgssFit()
                    .frame(width: HGSS.ds(64), height: HGSS.ds(26)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).offset(x: HGSS.ds(192), y: HGSS.ds(166))
            if let control, message == nil { controlCursor(control) }
            if let message {
                HGSSDialogueWindow(text: message, showsContinue: phase == .done).offset(y: 288)
                    .onTapGesture(perform: back)
            }
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
    }

    private func moveRow(_ row: Int) -> some View {
        let y = Layout.listTop + CGFloat(row) * Layout.rowPitch
        let item = firstRow + row
        return Group {
            if moves.indices.contains(item) {
                let move = moves[item]
                Button { control = nil; index == item ? select(item) : (index = item) } label: {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        typeIcon(MoveInformation.find(move)?.type ?? move.type ?? "normal").offset(x: HGSS.ds(6))
                        label(MoveDisplayName.name(for: move), x: 40, y: 0, width: 86, height: 16, ink: .white)
                        label("PP", x: 56, y: 16, width: 24, height: 16)
                        label("\(move.maxPP)/\(move.maxPP)", x: 80, y: 16, width: 40, height: 16, alignment: .trailing)
                    }
                    .frame(width: HGSS.ds(128), height: HGSS.ds(32)).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(MoveDisplayName.name(for: move))
                .accessibilityAddTraits(index == item ? .isSelected : [])
            } else {
                art("relearner-row-empty", fallback: Color(white: 0.7)).frame(width: HGSS.ds(128), height: HGSS.ds(32))
            }
        }
        .offset(y: HGSS.ds(y))
    }

    /// msg_0747 22–24 and the move description, in the purple panel and the page below it.
    private func details(_ move: GameMove) -> some View {
        let info = MoveInformation.find(move)
        let category = info?.damageClass ?? move.damageClass ?? "status"
        let power = info?.power ?? move.power
        return ZStack(alignment: .topLeading) {
            label(L10n.t("분류"), x: 136, y: 32, width: 72, height: 16, ink: .white)
            summaryArt("move-category-\(category)").frame(width: HGSS.ds(32), height: HGSS.ds(16))
                .offset(x: HGSS.ds(220), y: HGSS.ds(32))
                .accessibilityLabel(category == "physical" ? L10n.t("물리") : category == "special" ? L10n.t("특수") : L10n.t("변화"))
            label(L10n.t("위력"), x: 136, y: 48, width: 72, height: 16, ink: .white)
            label(power <= 1 ? "---" : String(power), x: 216, y: 48, width: 32, height: 16, alignment: .trailing)
            label(L10n.t("명중"), x: 136, y: 64, width: 72, height: 16, ink: .white)
            label(info?.accuracy.map(String.init) ?? "---", x: 216, y: 64, width: 32, height: 16, alignment: .trailing)
            Text(info?.localizedDescription ?? "").hgssDialogue(compact: true).hgssFit(lines: 5, minimumScale: HGSS.Fit.tight)
                .frame(width: HGSS.ds(116), height: HGSS.ds(76), alignment: .topLeading)
                .offset(x: HGSS.ds(138), y: HGSS.ds(82))
        }
    }

    private func arrow(up: Bool, enabled: Bool) -> some View {
        Button { scroll(up ? -1 : 1) } label: {
            art("relearner-arrow-\(up ? "up" : "down")\(enabled ? "" : "-disabled")").frame(width: HGSS.ds(40), height: HGSS.ds(24))
        }
        .buttonStyle(.plain).disabled(!enabled)
        .accessibilityLabel(up ? L10n.t("이전 기술") : L10n.t("다음 기술"))
    }

    /// Arrows take the small cursor at their own origin, the buttons the wide one over their plate.
    private func controlCursor(_ control: Control) -> some View {
        let small = control == .nextPage || control == .previousPage
        let x: CGFloat = switch control { case .nextPage: 0; case .previousPage: 40; case .teach: 120; case .back: 192 }
        return art(small ? "relearner-cursor-small" : "relearner-cursor-button")
            .frame(width: HGSS.ds(small ? 48 : 64), height: HGSS.ds(32))
            .offset(x: HGSS.ds(x), y: HGSS.ds(small ? 168 : 160))
            .allowsHitTesting(false)
    }

    private func press(_ control: Control) {
        switch control {
        case .nextPage: scroll(1)
        case .previousPage: scroll(-1)
        case .teach: if !moves.isEmpty { select(index) }
        case .back: back()
        }
    }

    // MARK: Drawing helpers

    private func label(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat,
                       ink: Color = HGSS.ink, alignment: Alignment = .leading) -> some View {
        Text(text).font(HGSS.font(22)).foregroundStyle(ink).hgssFit()
            .shadow(color: ink == .white ? .black.opacity(0.5) : .black.opacity(0.15), radius: 0, x: 2, y: 2)
            .frame(width: HGSS.ds(width), height: HGSS.ds(height), alignment: alignment)
            .offset(x: HGSS.ds(x), y: HGSS.ds(y))
    }

    private func typeIcon(_ type: String) -> some View {
        image("pc-type-\(type)\(GameText.isTranslated() ? "" : "-ko")", in: "HGSSBoxArtwork")
            .frame(width: HGSS.ds(32), height: HGSS.ds(16))
            .accessibilityLabel(PokemonTypeName.name(for: type) ?? type)
    }

    private func summaryArt(_ name: String) -> some View { image(name, in: "HGSSSummaryArtwork") }

    @ViewBuilder private func art(_ name: String, fallback: Color = .clear) -> some View {
        if let nsImage = Self.load(name, in: "HGSSMoveRelearnerArtwork", bundle: bundle) {
            Image(nsImage: nsImage).resizable().interpolation(.none)
        } else {
            fallback
        }
    }

    @ViewBuilder private func image(_ name: String, in directory: String) -> some View {
        if let nsImage = Self.load(name, in: directory, bundle: bundle) {
            Image(nsImage: nsImage).resizable().interpolation(.none)
        }
    }

    private static func load(_ name: String, in directory: String, bundle: Bundle) -> NSImage? {
        (bundle.url(forResource: name, withExtension: "png", subdirectory: directory)
            ?? bundle.url(forResource: name, withExtension: "png")).flatMap(NSImage.init(contentsOf:))
    }

    // MARK: Flow

    private func scroll(_ delta: Int) {
        firstRow = min(max(0, firstRow + delta), max(0, moves.count - Layout.rows))
        index = min(max(index, firstRow), firstRow + Layout.rows - 1)
    }

    private func moveCursor(to target: Int) {
        guard moves.indices.contains(target) else { return }
        index = target
        if index < firstRow { firstRow = index }
        if index >= firstRow + Layout.rows { firstRow = index - Layout.rows + 1 }
    }

    private func select(_ row: Int) {
        message = nil
        switch phase {
        case .party:
            guard party.indices.contains(row) else { return }
            index = row
            guard !relearnable(party[row].id).isEmpty else {
                message = L10n.t("미안하구나... 그 포켓몬이 떠올릴 수 있는 기술은 없는 것 같구나.")
                return
            }
            recipientID = party[row].id
            phase = .moves; index = 0; firstRow = 0; control = nil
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
        guard let move = moves.first(where: { $0.moveId == moveID }) else { return }
        guard onRelearn(moveID, pet.id, slot) else {
            message = L10n.t("기술을 떠올리지 못했어요. 하트비늘과 포켓몬은 그대로예요.")
            phase = .moves
            return
        }
        var after = pet.moves
        if slot < after.count { after[slot] = move } else { after.append(move) }
        // The panel owns these lines; PetView skips its field notice while this screen is open.
        var pages = Self.receipt(pokemon: PokemonDisplayName.name(of: pet), previous: pet.moves, current: after, remembered: move)
        message = pages.isEmpty ? nil : pages.removeFirst()
        receipt = pages
        phase = .done
    }

    /// Shared receipt pages, ending with HGSS msg_0747_00014 "remembered" instead of the level-up "learned".
    static func receipt(pokemon: String, previous: [GameMove], current: [GameMove], remembered move: GameMove) -> [String] {
        var pages = MoveLearningReceipt.messages(pokemon: pokemon, previous: previous, current: current)
        if !pages.isEmpty {
            pages[pages.count - 1] = L10n.t("{pokemon|은/는}\n잊고 있던 {move|을/를} 떠올렸다!",
                                            ["pokemon": pokemon, "move": MoveDisplayName.name(for: move)])
        }
        return pages
    }

    private func back() {
        switch phase {
        case .done: if receipt.isEmpty { onBack() } else { message = receipt.removeFirst() }
        case .party: if message != nil { message = nil } else { onBack() }
        case .moves, .learning:
            if message != nil { message = nil; return }
            // Overlay 68's RETURN ends the relearner; here that is back to the bag (user choice 2026-12-03).
            onBack()
        }
    }

    /// Bottom row: ←/→ walk the arrows and buttons, ↑ returns to the list, Enter presses.
    private func handleControl(_ key: GameKey, _ focused: Control) -> Bool {
        switch key {
        case .left: control = Control(rawValue: max(0, focused.rawValue - 1))
        case .right: control = Control(rawValue: min(Control.allCases.count - 1, focused.rawValue + 1))
        case .up: control = nil
        case .confirm: press(focused)
        default: return false
        }
        return true
    }

    private func handle(_ key: GameKey) -> Bool {
        if key == .help { return false }
        if key == .back || key == .cancel { back(); return true }
        switch phase {
        case .party:
            // Arrows dismiss the "nothing to remember" line and still move the cursor.
            if message != nil { message = nil; if key == .confirm { return true } }
            if key == .confirm { index == party.count ? back() : select(index) }
            else { index = GamePartyNavigation.move(key, index: index, count: party.count) }
        case .moves:
            if message != nil { if key == .confirm { message = nil }; return true }
            if let focused = control { return handleControl(key, focused) }
            switch key {
            case .confirm: select(index)
            case .up: moveCursor(to: index - 1)
            case .down:
                if index >= moves.count - 1 { control = .teach } else { moveCursor(to: index + 1) }
            case .left: moveCursor(to: max(0, index - Layout.rows))
            case .right: moveCursor(to: min(moves.count - 1, index + Layout.rows))
            default: return false
            }
        case .done: if key == .confirm { back() }
        case .learning: break
        }
        return true
    }
}
