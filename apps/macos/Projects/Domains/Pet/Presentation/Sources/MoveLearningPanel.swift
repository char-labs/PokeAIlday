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
        CGRect(x: 16, y: 48 + slot * 64, width: 268, height: 64)
    }
    static let nameplate = CGRect(x: 312, y: 56, width: 200, height: 68)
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
            if flow.phase == .replacement { replacementCanvas }
            else { dialogueCanvas }
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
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

    /// Original NARC162 char2/palette0/map10, cropped to the DS visible192 rows.
    /// Text/cursor overlays follow those original row boundaries; they are not bitmap-font replicas.
    private var replacementCanvas: some View {
        ZStack(alignment: .topLeading) {
            if let url = assetBundle.url(forResource: "summary-moves", withExtension: "png", subdirectory: "HGSSSummaryArtwork")
                ?? assetBundle.url(forResource: "summary-moves", withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.none).frame(width: 512, height: 384)
            }
            Text("기술").font(HGSS.font(14)).frame(height: 16).offset(x: 16, y: 16)
            ForEach(0...pokemon.moves.count, id: \.self) { slot in
                let value = slot < pokemon.moves.count ? pokemon.moves[slot] : move
                let rect = MoveLearningLayout.row(slot)
                Button {
                    if flow.selectedSlot == slot { perform(flow.handle(.confirm, moveCount: pokemon.moves.count, busy: busy)) }
                    else if !busy { flow.selectedSlot = slot }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(MoveDisplayName.name(for: value)).font(HGSS.font(18)).lineLimit(1)
                        HStack {
                            Text(typeName(MoveInformation.find(value)?.type ?? value.type ?? "normal"))
                            Spacer()
                            Text("PP \(value.pp)/\(value.maxPP)")
                        }.font(HGSS.font(16))
                    }
                    .padding(.horizontal, 12).frame(width: rect.width, height: rect.height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(busy).offset(x: rect.minX, y: rect.minY)
                .accessibilityAddTraits(flow.selectedSlot == slot ? .isSelected : [])
            }
            let selected = MoveLearningLayout.row(flow.selectedSlot)
            Canvas { context, size in
                let length: CGFloat = 10, thickness: CGFloat = 2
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
            VStack(alignment: .leading, spacing: 4) {
                Text(PokemonDisplayName.name(for: pokemon.name)).font(HGSS.font(18)).lineLimit(1)
                Text("Lv.\(levelOverride ?? pokemon.progression.profile.level)").font(HGSS.font(16))
            }
            .frame(width: 184, height: 60, alignment: .leading).offset(x: 320, y: 60)
            replacementDetails.frame(width: 184, height: 176, alignment: .topLeading).offset(x: 320, y: 132)
            Button("선택") { perform(flow.handle(.confirm, moveCount: pokemon.moves.count, busy: busy)) }
                .buttonStyle(.plain).disabled(busy).font(HGSS.font(16)).foregroundStyle(.white)
                .frame(width: 184, height: 32).offset(x: 320, y: 320)
            Text("Esc · 돌아가기").font(HGSS.font(14)).offset(x: 320, y: 358)
        }
        .frame(width: MoveLearningLayout.canvas.width, height: MoveLearningLayout.canvas.height, alignment: .topLeading)
    }

    private var replacementDetails: some View {
        let value = highlighted
        let info = MoveInformation.find(value)
        return VStack(alignment: .leading, spacing: 4) {
            Text(info?.damageClass == "physical" ? "물리" : info?.damageClass == "special" ? "특수" : "변화")
            HStack {
                Text("위력 \((info?.power ?? value.power) == 0 ? "—" : String(info?.power ?? value.power))")
                Spacer()
                Text("명중 \(info?.accuracy.map(String.init) ?? "—")")
            }
            if let info { ScrollView { Text(info.description).frame(maxWidth: .infinity, alignment: .leading) } }
        }.font(HGSS.font(14))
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
