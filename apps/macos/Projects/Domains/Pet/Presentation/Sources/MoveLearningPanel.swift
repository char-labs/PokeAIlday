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
            return LearningText.invitation(pokemon: PokemonDisplayName.name(for: pokemon.name), move: MoveDisplayName.name(for: move))
        case .capacity: return "하지만 기술을 4개 알고 있으므로\n더 이상 기술을 배울 수 없다!"
        case .offer: return pokemon.moves.count < 4 ? "새로운 기술을 배우겠습니까?" : "다른 기술을 잊게 하겠습니까?"
        case .replacement: return "어느 기술을 잊게 하겠습니까?"
        case .confirmForget(let slot):
            return "\(LearningText.object(MoveDisplayName.name(for: pokemon.moves[slot])))\n잊게 하겠습니까?"
        case .cancelled: return "그럼..."
        case .confirmGiveUp:
            return "\(LearningText.object(MoveDisplayName.name(for: move)))\n배우는 것을 포기하겠습니까?"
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
            Button {
                perform(flow.handle(.confirm, moveCount: pokemon.moves.count, busy: busy))
            } label: {
                Text(message).font(HGSS.font(20)).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(14)
            }
            .buttonStyle(.plain).disabled(showsAnswers || busy)
            .frame(width: MoveLearningLayout.dialog.width, height: MoveLearningLayout.dialog.height)
            .background(HGSSFrame().fill(.white))
            .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
            .offset(x: MoveLearningLayout.dialog.minX, y: MoveLearningLayout.dialog.minY)
            if showsAnswers {
                VStack(spacing: 4) {
                    answerButton("예", yes: true)
                    answerButton("아니요", yes: false)
                }
                .padding(6)
                .frame(width: MoveLearningLayout.answers.width, height: MoveLearningLayout.answers.height)
                .background(HGSSFrame().fill(.white))
                .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
                .offset(x: MoveLearningLayout.answers.minX, y: MoveLearningLayout.answers.minY)
            } else {
                Text("▼").font(HGSS.font(16)).offset(x: 480, y: 354).accessibilityHidden(true)
            }
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
    }

    private var replacementPokemonInfo: some View {
        ZStack(alignment: .topLeading) {
            summaryArtwork("summary-learn-info", width: 512, height: 384)
            Text("HP").font(HGSS.font(18)).offset(x: 40, y: 50)
            Text("\(pokemon.hp)/\(pokemon.maxHP)").font(HGSS.font(18))
                .frame(width: 112, alignment: .trailing).offset(x: 168, y: 50)
            HGSSHPBar(current: pokemon.hp, maximum: pokemon.maxHP)
                .frame(width: 144, height: 12).offset(x: 136, y: 80)
            ForEach(Array(["공격", "방어", "특수공격", "특수방어", "스피드"].enumerated()), id: \.offset) { index, title in
                Text(title).font(HGSS.font(18)).offset(x: 48, y: CGFloat(96 + index * 32))
                Text(statValue(index + 1))
                    .font(HGSS.font(18)).frame(width: 64, alignment: .trailing)
                    .offset(x: 208, y: CGFloat(96 + index * 32))
            }
            Text(PokemonDisplayName.name(for: pokemon.name)).font(HGSS.font(18))
                .frame(width: 176, alignment: .leading).offset(x: 320, y: 62)
            Text("Lv.\(levelOverride ?? pokemon.progression.profile.level)").font(HGSS.font(18)).offset(x: 320, y: 94)
            if let image = HGSSBattleSpriteStore.image(name: pokemon.name, back: false, bundle: assetBundle) {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                    .frame(width: 160, height: 160).offset(x: 328, y: 130)
                    .accessibilityLabel(PokemonDisplayName.name(for: pokemon.name))
            }
            Text(pokemon.ability?.summary ?? "")
                .font(HGSS.font(16)).frame(width: 272, height: 88, alignment: .topLeading).offset(x: 16, y: 274)
            Text(pokemon.heldItemDisplayName ?? "지닌 도구 없음")
                .font(HGSS.font(16)).frame(width: 176, alignment: .leading).offset(x: 320, y: 330)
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
            Text("어느 기술을\n잊게 하겠습니까?")
                .font(HGSS.font(16)).lineSpacing(2)
                .frame(width: 216, height: 40, alignment: .leading).offset(x: 280, y: 18)
            replacementDetails
            Button("돌아가기") { perform(flow.handle(.cancel, moveCount: pokemon.moves.count, busy: busy)) }
                .buttonStyle(.plain).disabled(busy).font(HGSS.font(18)).foregroundStyle(.white)
                .frame(width: MoveLearningLayout.back.width, height: MoveLearningLayout.back.height)
                .contentShape(Rectangle()).offset(x: MoveLearningLayout.back.minX, y: MoveLearningLayout.back.minY)
                .help("Esc · 돌아가기")
        }
        .frame(width: MoveLearningLayout.canvas.width, height: MoveLearningLayout.canvas.height, alignment: .topLeading)
        .clipped()
    }

    private func replacementRow(_ slot: Int) -> some View {
        let value = slot < pokemon.moves.count ? pokemon.moves[slot] : move
        let rect = MoveLearningLayout.row(slot)
        let type = MoveInformation.find(value)?.type ?? value.type ?? "normal"
        return Button {
            if flow.selectedSlot == slot { perform(flow.handle(.confirm, moveCount: pokemon.moves.count, busy: busy)) }
            else if !busy { flow.selectedSlot = slot }
        } label: {
            ZStack(alignment: .topLeading) {
                Text(MoveDisplayName.name(for: value)).font(HGSS.font(18)).lineLimit(1)
                    .minimumScaleFactor(0.8).frame(width: 152, alignment: .leading).offset(x: 80, y: 6)
                Text(typeName(type)).font(HGSS.font(16, bold: true)).foregroundStyle(.white)
                    .frame(width: 60, height: 24)
                    .background(typeBadgeColor(type), in: HGSSFrame(radius: 4))
                    .overlay { HGSSFrame(radius: 4).stroke(.white.opacity(0.6), lineWidth: 2) }
                    .offset(x: 8, y: 6)
                Text("PP").font(HGSS.font(18)).offset(x: 104, y: 36)
                Text("\(value.pp)/\(value.maxPP)").font(HGSS.font(18))
                    .frame(width: 88, alignment: .trailing).offset(x: 144, y: 36)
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
        let categoryName = category == "physical" ? "물리" : category == "special" ? "특수" : "변화"
        return ZStack(alignment: .topLeading) {
            Text("분류").offset(x: 288, y: 68)
            summaryArtwork("move-category-\(category)", width: 64, height: 32)
                .offset(x: 436, y: 64).accessibilityLabel(categoryName)
            Text("위력").offset(x: 288, y: 100)
            Text((info?.power ?? value.power) <= 1 ? "—" : String(info?.power ?? value.power))
                .frame(width: 56, alignment: .trailing).offset(x: 436, y: 100)
            Text("명중").offset(x: 288, y: 132)
            Text(info?.accuracy.map(String.init) ?? "—")
                .frame(width: 56, alignment: .trailing).offset(x: 436, y: 132)
            ScrollView {
                Text(info?.description ?? "")
                    .font(HGSS.font(16)).lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .scrollIndicators(.hidden)
            .frame(width: MoveLearningLayout.details.width, height: MoveLearningLayout.details.height)
            .offset(x: MoveLearningLayout.details.minX, y: MoveLearningLayout.details.minY)
        }
        .font(HGSS.font(18))
        .frame(width: 512, height: 384, alignment: .topLeading)
        .allowsHitTesting(!busy)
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

    private func typeBadgeColor(_ type: String) -> Color {
        switch type {
        case "grass": Color(red: 0.29, green: 0.51, blue: 0.16)
        case "poison": Color(red: 0.56, green: 0.27, blue: 0.56)
        case "fire": Color(red: 0.71, green: 0.29, blue: 0.16)
        case "water": Color(red: 0.25, green: 0.43, blue: 0.69)
        case "electric": Color(red: 0.59, green: 0.45, blue: 0.08)
        case "ice": Color(red: 0.22, green: 0.49, blue: 0.55)
        case "fighting": Color(red: 0.63, green: 0.22, blue: 0.16)
        case "ground": Color(red: 0.59, green: 0.44, blue: 0.25)
        case "flying": Color(red: 0.45, green: 0.38, blue: 0.64)
        case "psychic": Color(red: 0.67, green: 0.24, blue: 0.43)
        case "bug": Color(red: 0.42, green: 0.47, blue: 0.13)
        case "rock": Color(red: 0.53, green: 0.45, blue: 0.22)
        case "ghost": Color(red: 0.37, green: 0.33, blue: 0.53)
        case "dragon": Color(red: 0.35, green: 0.29, blue: 0.65)
        case "dark": Color(red: 0.39, green: 0.34, blue: 0.32)
        case "steel": Color(red: 0.40, green: 0.45, blue: 0.50)
        default: Color(red: 0.47, green: 0.45, blue: 0.36)
        }
    }

    private func answerButton(_ title: String, yes: Bool) -> some View {
        Button {
            perform(flow.answer(yes, moveCount: pokemon.moves.count, busy: busy))
        } label: {
            Text((flow.selectsYes == yes ? "▶ " : "   ") + title)
                .font(HGSS.font(18)).frame(maxWidth: .infinity, alignment: .leading).padding(4)
        }.buttonStyle(.plain).disabled(busy)
    }

    private func perform(_ action: MoveLearningFlow.Action?) {
        switch action {
        case .learn(let slot): if let id = move.moveId { onLearn(id, slot) }
        case .later: onLater()
        case nil: break
        }
    }
    private func typeName(_ type: String) -> String {
        ["normal":"노말", "fire":"불꽃", "water":"물", "grass":"풀", "electric":"전기", "ice":"얼음", "fighting":"격투", "poison":"독", "ground":"땅", "flying":"비행", "psychic":"에스퍼", "bug":"벌레", "rock":"바위", "ghost":"고스트", "dragon":"드래곤", "dark":"악", "steel":"강철"][type] ?? "—"
    }
}
