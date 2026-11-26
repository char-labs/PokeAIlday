import AppKit
import PetDomain
import SwiftUI

/// HGSS battle_command.c6317–6405: dialogue, Yes/No, move summary, give-up confirmation.
struct MoveLearningFlow {
    enum Phase: Equatable { case invitation, capacity, offer, replacement, confirmForget(Int), confirmGiveUp, cancelled }
    enum Action: Equatable { case learn(Int), later }
    var inBattle = false
    var phase: Phase = .invitation
    var selectedSlot = 0
    var selectsYes = false

    mutating func handle(_ key: GameKey, moveCount: Int, busy: Bool = false) -> Action? {
        guard !busy else { return nil }
        if key == .cancel || key == .back {
            if inBattle {
                switch phase {
                case .replacement, .offer: phase = .cancelled
                case .confirmGiveUp: phase = .invitation
                case .invitation: phase = .capacity
                case .capacity: phase = .offer
                case .cancelled: phase = .confirmGiveUp
                case .confirmForget: phase = .replacement
                }
                selectsYes = false
                return nil
            }
            switch phase {
            case .replacement: phase = .offer
            case .confirmForget: phase = .replacement
            case .confirmGiveUp: phase = moveCount >= 4 ? .replacement : .offer
            default: return .later
            }
            selectsYes = false
            return nil
        }
        switch phase {
        case .replacement:
            switch key {
            case .up, .left, .down, .right, .number:
                selectedSlot = GameListNavigation.move(key, index: selectedSlot, selectable: Array(0...moveCount))
            case .confirm:
                if inBattle {
                    if selectedSlot < moveCount { return .learn(selectedSlot) }
                    phase = .cancelled
                } else { phase = selectedSlot < moveCount ? .confirmForget(selectedSlot) : .confirmGiveUp }
                selectsYes = false
            default: break
            }
        case .offer, .confirmForget, .confirmGiveUp:
            switch key {
            case .up, .left: selectsYes = true
            case .down, .right: selectsYes = false
            case .confirm: return answer(selectsYes, moveCount: moveCount)
            default: break
            }
        case .invitation:
            if key == .confirm { phase = moveCount >= 4 ? .capacity : .offer }
        case .capacity:
            if key == .confirm { phase = .offer }
        case .cancelled:
            if key == .confirm { phase = .confirmGiveUp }
        }
        return nil
    }

    mutating func answer(_ yes: Bool, moveCount: Int, busy: Bool = false) -> Action? {
        guard !busy else { return nil }
        let previousPhase = phase
        selectsYes = yes
        defer { if phase != previousPhase { selectsYes = false } }
        switch phase {
        case .offer:
            if yes {
                if moveCount < 4 { return .learn(moveCount) }
                phase = .replacement
            } else { phase = inBattle ? .cancelled : .confirmGiveUp }
        case .confirmForget(let slot):
            if yes { return .learn(slot) }
            phase = .replacement
        case .confirmGiveUp:
            if yes { return .learn(-1) }
            phase = inBattle ? .invitation : .offer
        default: break
        }
        return nil
    }
}

enum MoveLearningLayout {
    static let canvas = CGSize(width: 512, height: 384)
    static let dialog = CGRect(x: 0, y: 288, width: 512, height: 96)
    static let answers = CGRect(x: 400, y: 200, width: 104, height: 80)
    static func row(_ slot: Int) -> CGRect {
        CGRect(x: 8, y: slot == 4 ? 304 : 16 + slot * 64, width: 248, height: 64)
    }
    static let categoryCell = CGRect(x: 436, y: 64, width: 64, height: 30)
    static let details = CGRect(x: 280, y: 168, width: 216, height: 144)
    static let back = CGRect(x: 380, y: 336, width: 120, height: 32)
}

struct MoveLearningPanel: View {
    let pokemon: GamePokemon
    let move: GameMove
    let onLearn: (Int, Int) -> Void
    let onLater: () -> Void
    var feedback: String? = nil
    var busy = false
    var inBattle = false
    var levelOverride: Int? = nil
    var remembering = false
    @State var flow = MoveLearningFlow()
    @Environment(\.hgssAssetBundle) private var assetBundle
    private var replacementsVisible: Bool {
        if case .replacement = flow.phase { return true }
        if case .confirmForget = flow.phase { return true }
        return false
    }
    private var showsAnswers: Bool {
        switch flow.phase {
        case .offer, .confirmForget, .confirmGiveUp: true
        default: false
        }
    }
    private var highlighted: GameMove {
        replacementsVisible && pokemon.moves.indices.contains(flow.selectedSlot) ? pokemon.moves[flow.selectedSlot] : move
    }
    private var message: String {
        if let feedback { return feedback }
        switch flow.phase {
        case .invitation:
            let name = PokemonDisplayName.name(of: pokemon), moveName = MoveDisplayName.name(for: move)
            return remembering ? LearningText.rememberInvitation(pokemon: name, move: moveName)
                : LearningText.invitation(pokemon: name, move: moveName)
        case .capacity: return L10n.t("하지만 기술을 4개 알고 있으므로\n더 이상 기술을 배울 수 없다!")
        case .offer: return pokemon.moves.count < 4 ? L10n.t("새로운 기술을 배우겠습니까?") : L10n.t("다른 기술을 잊게 하겠습니까?")
        case .replacement: return L10n.t("어느 기술을 잊게 하겠습니까?")
        case .confirmForget(let slot):
            return L10n.t("{move|을/를}\n잊게 하겠습니까?", ["move": MoveDisplayName.name(for: pokemon.moves[slot])])
        case .cancelled: return L10n.t("그럼...")
        case .confirmGiveUp:
            return L10n.t("{move|을/를}\n배우는 것을 포기하겠습니까?", ["move": MoveDisplayName.name(for: move)])
        }
    }

    var body: some View {
        Group {
            if flow.phase == .replacement {
                if inBattle {
                    VStack(spacing: 0) { replacementPokemonInfo; replacementCanvas }
                } else { replacementCanvas }
            } else { dialogueCanvas }
        }
        .frame(width: 512, height: inBattle && flow.phase == .replacement ? 768 : 384, alignment: .topLeading)
        .foregroundStyle(HGSS.ink)
        .gameKeyboard(priority: 40) { key in
            if key == .confirm, flow.phase == .replacement, !canReplace(flow.selectedSlot) { return true }
            perform(flow.handle(key, moveCount: pokemon.moves.count, busy: busy))
            return true
        }
        .onAppear {
            flow.inBattle = inBattle
            if inBattle && pokemon.moves.count < 4, let id = move.moveId { onLearn(id, pokemon.moves.count) }
        }
        .onChange(of: move.moveId) { _, _ in
            flow = MoveLearningFlow(inBattle: inBattle)
            if inBattle && pokemon.moves.count < 4, let id = move.moveId { onLearn(id, pokemon.moves.count) }
        }
        .onChange(of: pokemon.id) { _, _ in flow = MoveLearningFlow(inBattle: inBattle) }
    }

    private var dialogueCanvas: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if showsAnswers {
                    HGSSBattleMessageBox(text: message).accessibilityAddTraits(.isStaticText)
                } else {
                    Button {
                        perform(flow.handle(.confirm, moveCount: pokemon.moves.count, busy: busy))
                    } label: {
                        HGSSBattleMessageBox(text: message, showsContinue: true)
                    }
                    .buttonStyle(.plain).disabled(busy)
                }
            }
            .offset(x: MoveLearningLayout.dialog.minX, y: MoveLearningLayout.dialog.minY)
            if showsAnswers {
                VStack(spacing: 4) {
                    answerButton(L10n.t("예"), yes: true)
                    answerButton(L10n.t("아니요"), yes: false)
                }
                .padding(6)
                .frame(width: MoveLearningLayout.answers.width, height: MoveLearningLayout.answers.height)
                .background(HGSSFrame().fill(.white))
                .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
                .offset(x: MoveLearningLayout.answers.minX, y: MoveLearningLayout.answers.minY)
            }
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
    }

    private var replacementPokemonInfo: some View {
        ZStack(alignment: .topLeading) {
            summaryArtwork("summary-learn-info", width: 512, height: 384)
            Text("HP").hgssDialogue(compact: true).offset(x: 40, y: 50)
            Text("\(pokemon.hp)/\(pokemon.maxHP)").hgssDialogue(compact: true)
                .frame(width: 112, alignment: .trailing).offset(x: 168, y: 50)
            HGSSHPBar(current: pokemon.hp, maximum: pokemon.maxHP)
                .frame(width: 144, height: 12).offset(x: 136, y: 80)
            ForEach(Array([L10n.t("공격"), L10n.t("방어"), L10n.t("특수공격"), L10n.t("특수방어"), L10n.t("스피드")].enumerated()), id: \.offset) { index, title in
                Text(title).hgssDialogue(compact: true).offset(x: 48, y: CGFloat(96 + index * 32))
                Text(statValue(index + 1))
                    .hgssDialogue(compact: true).frame(width: 64, alignment: .trailing)
                    .offset(x: 208, y: CGFloat(96 + index * 32))
            }
            Text(PokemonDisplayName.name(of: pokemon)).hgssDialogue().hgssFit()
                .frame(width: 176, alignment: .leading).offset(x: 320, y: 62)
            Text("Lv.\(levelOverride ?? pokemon.progression.profile.level)").hgssDialogue(compact: true).offset(x: 320, y: 94)
            if let image = HGSSBattleSpriteStore.image(name: pokemon.name, back: false, bundle: assetBundle) {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                    .frame(width: 160, height: 160).offset(x: 328, y: 130)
                    .accessibilityLabel(PokemonDisplayName.name(of: pokemon))
            }
            Text(pokemon.ability?.summary ?? "")
                .hgssMediumText(size: HGSS.ds(8), ink: HGSS.ink).frame(width: 272, height: 88, alignment: .topLeading).offset(x: 16, y: 274)
            Text(pokemon.heldItemDisplayName ?? L10n.t("지닌 도구 없음"))
                .hgssMediumText(size: HGSS.ds(8), ink: HGSS.ink).frame(width: 176, alignment: .leading).offset(x: 320, y: 330)
        }
        .frame(width: 512, height: 384, alignment: .topLeading).clipped()
    }

    /// NARC162 page1: move-learning map18 and the map21 description pane.
    private var replacementCanvas: some View {
        ZStack(alignment: .topLeading) {
            summaryArtwork("summary-learn-moves", width: 512, height: 384)
            summaryArtwork("summary-move-details", width: 256, height: 316)
                .offset(x: 256, y: 12)
            ForEach(0...pokemon.moves.count, id: \.self) { slot in
                replacementRow(slot)
            }
            let selected = MoveLearningLayout.row(flow.selectedSlot)
            Canvas { context, size in
                let length: CGFloat = 12, thickness: CGFloat = 4
                for x in [CGFloat(0), size.width - length] {
                    for y in [CGFloat(0), size.height - thickness] {
                        context.fill(Path(CGRect(x: x, y: y, width: length, height: thickness)), with: .color(HGSS.coral))
                    }
                }
                for x in [CGFloat(0), size.width - thickness] {
                    for y in [CGFloat(0), size.height - length] {
                        context.fill(Path(CGRect(x: x, y: y, width: thickness, height: length)), with: .color(HGSS.coral))
                    }
                }
            }
            .frame(width: selected.width, height: selected.height).offset(x: selected.minX, y: selected.minY)
            .allowsHitTesting(false).accessibilityHidden(true)
            Text(L10n.t("어느 기술을\n잊게 하겠습니까?"))
                .hgssMediumText(size: HGSS.ds(9), ink: HGSS.ink)
                .lineSpacing(2).hgssFit(lines: 2, minimumScale: HGSS.Fit.gentle)
                .frame(width: 216, height: 44, alignment: .topLeading).offset(x: 280, y: 18)
            replacementDetails
            Button(L10n.t("돌아가기")) { perform(flow.handle(.cancel, moveCount: pokemon.moves.count, busy: busy)) }
                .buttonStyle(.plain).disabled(busy).hgssDialogue(ink: .white)
                .frame(width: MoveLearningLayout.back.width, height: MoveLearningLayout.back.height)
                .contentShape(Rectangle()).offset(x: MoveLearningLayout.back.minX, y: MoveLearningLayout.back.minY)
                .help(L10n.t("Esc · 돌아가기"))
        }
        .frame(width: MoveLearningLayout.canvas.width, height: MoveLearningLayout.canvas.height, alignment: .topLeading)
        .clipped()
    }

    private func replacementRow(_ slot: Int) -> some View {
        let value = slot < pokemon.moves.count ? pokemon.moves[slot] : move
        let rect = MoveLearningLayout.row(slot)
        let type = MoveInformation.find(value)?.type ?? value.type ?? "normal"
        return Button {
            if flow.selectedSlot == slot, canReplace(slot) { perform(flow.handle(.confirm, moveCount: pokemon.moves.count, busy: busy)) }
            else if !busy { flow.selectedSlot = slot }
        } label: {
            ZStack(alignment: .topLeading) {
                VStack(alignment: .trailing, spacing: 5) {
                    HStack(spacing: 12) {
                        Text(typeName(type)).hgssDialogue(ink: .white, compact: true)
                            .hgssFit()
                            .padding(.horizontal, 4)
                            .frame(width: 68, height: 24)
                            .background(typeBadgeColor(type), in: HGSSFrame(radius: 4))
                            .overlay { HGSSFrame(radius: 4).strokeBorder(.white.opacity(0.6), lineWidth: 2) }
                        Text(MoveDisplayName.name(for: value)).hgssDialogue().hgssFit(minimumScale: HGSS.Fit.gentle).frame(width: 144, alignment: .leading)
                    }
                    .frame(height: 30)
                    HStack {
                        Text("PP").hgssDialogue(compact: true)
                        Spacer(minLength: 0)
                        Text("\(value.pp)/\(value.maxPP)").hgssDialogue(compact: true)
                    }
                    .frame(width: 144)
                }
                .offset(x: 8)
            }
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(busy).offset(x: rect.minX, y: rect.minY)
        .accessibilityLabel("\(MoveDisplayName.name(for: value)), \(typeName(type)), PP \(value.pp)/\(value.maxPP)")
        .accessibilityAddTraits(flow.selectedSlot == slot ? .isSelected : [])
    }

    private var replacementDetails: some View {
        let value = highlighted
        let info = MoveInformation.find(value)
        let category = info?.damageClass ?? "status"
        let categoryName = category == "physical" ? L10n.t("물리") : category == "special" ? L10n.t("특수") : L10n.t("변화")
        let categoryCell = MoveLearningLayout.categoryCell
        return ZStack(alignment: .topLeading) {
            Text(L10n.t("분류")).hgssDialogue(compact: true).offset(x: 288, y: 68)
            summaryArtwork("move-category-\(category)", width: 48, height: 24)
                .frame(width: categoryCell.width, height: categoryCell.height)
                .offset(x: categoryCell.minX, y: categoryCell.minY).accessibilityLabel(categoryName)
            Text(L10n.t("위력")).hgssDialogue(compact: true).offset(x: 288, y: 100)
            Text((info?.power ?? value.power) <= 1 ? "—" : String(info?.power ?? value.power))
                .hgssDialogue(compact: true).frame(width: 56, alignment: .trailing).offset(x: 436, y: 100)
            Text(L10n.t("명중")).hgssDialogue(compact: true).offset(x: 288, y: 132)
            Text(info?.accuracy.map(String.init) ?? "—")
                .hgssDialogue(compact: true).frame(width: 56, alignment: .trailing).offset(x: 436, y: 132)
            ScrollView {
                Text(canReplace(flow.selectedSlot) ? info?.localizedDescription ?? "" : L10n.t("잊을 수 없는 비전 기술"))
                    .hgssDialogue(compact: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .scrollIndicators(.hidden)
            .frame(width: MoveLearningLayout.details.width, height: MoveLearningLayout.details.height)
            .offset(x: MoveLearningLayout.details.minX, y: MoveLearningLayout.details.minY)
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
        .allowsHitTesting(!busy)
    }

    private func canReplace(_ slot: Int) -> Bool {
        !pokemon.moves.indices.contains(slot) || MachineLearning.canForget(pokemon.moves[slot])
    }

    private func statValue(_ index: Int) -> String {
        guard let values = pokemon.serverStats?.values, values.indices.contains(index) else { return "—" }
        return String(values[index])
    }

    @ViewBuilder
    private func summaryArtwork(_ name: String, width: CGFloat, height: CGFloat) -> some View {
        if let url = assetBundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSSummaryArtwork")
            ?? assetBundle.url(forResource: name, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().interpolation(.none).frame(width: width, height: height)
        }
    }

    private func typeBadgeColor(_ type: String) -> Color { HGSS.typeColor(type) }

    private func answerButton(_ title: String, yes: Bool) -> some View {
        Button {
            perform(flow.answer(yes, moveCount: pokemon.moves.count, busy: busy))
        } label: {
            HStack(spacing: 4) {
                Text("▶").font(HGSS.text(.secondary))
                    .frame(width: HGSS.ds(9))
                    .opacity(flow.selectsYes == yes ? 1 : 0)
                    .accessibilityHidden(true)
                Text(title).hgssDialogue().lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(busy)
        .accessibilityAddTraits(flow.selectsYes == yes ? .isSelected : [])
    }

    private func perform(_ action: MoveLearningFlow.Action?) {
        switch action {
        case .learn(let slot): if let id = move.moveId { onLearn(id, slot) }
        case .later: onLater()
        case nil: break
        }
    }
    private func typeName(_ type: String) -> String {
        PokemonTypeName.name(for: type) ?? "—"
    }
}
