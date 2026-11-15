import AppKit
import PetDomain
import SwiftUI

struct PartyPokemonSummaryView: View {
    let pokemon: GamePokemon
    let sprite: NSImage?
    let isActive: Bool
    let onBack: () -> Void
    let onHeal: () -> Void
    let onChooseActive: () -> Void
    let canChooseActive: Bool
    var onEvolve: (() -> Void)? = nil
    var spriteScale: CGFloat = 1
    var onLearn: ((Int, Int) -> Void)? = nil
    var learningFeedback: String? = nil
    var learningBusy = false
    var onLearningShown: (GameMove) -> Void = { _ in }
    @State private var hidesLearning = false
    @State private var inspectedMove: GameMove?
    @State private var moveCursor = 0
    /// Arrow-key focus on the bottom button row; nil while the tabs/moves above have focus.
    @State private var footerCursor: Int?
    @State var page = SummaryPage.condition

    enum SummaryPage: String, CaseIterable {
        case condition, stats, moves

        var title: String {
            switch self {
            case .condition: L10n.t("상태", context: "summary-tab")
            case .stats: L10n.t("능력치")
            case .moves: L10n.t("기술")
            }
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            HGSSChoiceTabs(values: SummaryPage.allCases, selection: $page, title: { $0.title })
            HStack(alignment: .top, spacing: 6) {
              VStack(alignment: .leading, spacing: 0) {
                Text(page.title).font(HGSS.font(18)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                summaryTable
                    .padding(.leading, HGSS.ds(12))
                    .padding(.trailing, HGSS.ds(4))
              }
              .frame(maxWidth: .infinity)
              .background(HGSS.coral)
              .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
              VStack(spacing: 6) {
                HStack(spacing: 4) {
                    HGSSBallMark(pixelScale: 2)
                    Text(PokemonDisplayName.name(for: pokemon.name)).font(HGSS.font(18)).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(HGSS.slate)
                Text("Lv.\(pokemon.progression.profile.level)").font(HGSS.font(18))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let sprite {
                    Image(nsImage: sprite).resizable().interpolation(.none).scaledToFit()
                        .frame(maxWidth: 160, maxHeight: 160).layoutPriority(-1).scaleEffect(spriteScale).accessibilityHidden(true)
                }
                if pokemon.hp == 0 {
                    Text(L10n.t("기절").localizedCapitalized).font(HGSS.font(16))
                } else if let status = pokemon.status {
                    Text(status.displayName.localizedCapitalized).font(HGSS.font(16))
                }
                if let item = pokemon.heldItemDisplayName { Text(item).font(HGSS.font(12)).lineLimit(1) }
                Text(isActive ? L10n.t("대표 펫") : L10n.t("보유 포켓몬")).font(HGSS.font(14))
                    .padding(4).background(HGSS.slate.opacity(0.35))
              }
              .frame(width: HGSS.ds(100))
              .foregroundStyle(HGSS.ink)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            HStack {
                Button(L10n.t("포켓몬으로")) { onBack() }
                    .buttonStyle(HGSSButtonStyle(selected: footerCursor == 0))
                Spacer()
                Button(L10n.t("회복 도구")) { onHeal() }
                    .buttonStyle(HGSSButtonStyle(selected: footerCursor == 1))
                if let onEvolve {
                    Button(L10n.t("진화 시작"), action: onEvolve).disabled(!canChooseActive)
                        .buttonStyle(HGSSButtonStyle(selected: footerCursor == 2))
                } else {
                    Button(isActive ? L10n.t("현재 대표 펫") : L10n.t("대표 펫으로 변경")) { onChooseActive() }
                        .disabled(isActive || !canChooseActive)
                        .buttonStyle(HGSSButtonStyle(selected: footerCursor == 2))
                }
            }
        }
        .padding(6)
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height)
        .background(HGSS.paper)
        .font(HGSS.font(16))
        .buttonStyle(HGSSButtonStyle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("{pokemon} 상태", ["pokemon": PokemonDisplayName.name(for: pokemon.name)]))
        .overlay {
            if let inspectedMove {
                MoveInformationPanel(move: inspectedMove, onClose: { self.inspectedMove = nil })
            }
        }
        .overlay {
            if !hidesLearning, let move = pokemon.learning?.pending.first, let onLearn {
                MoveLearningPanel(pokemon: pokemon, move: move, onLearn: onLearn, onLater: { hidesLearning = true }, feedback: learningFeedback, busy: learningBusy)
                    .onAppear { onLearningShown(move) }
            }
        }
        .gameKeyboard(priority: 20) { key in
            if let cursor = footerCursor {
                switch key {
                case .up: footerCursor = nil
                case .left, .right:
                    let enabled = footerEnabled.indices.filter { footerEnabled[$0] }
                    let at = enabled.firstIndex(of: cursor) ?? 0
                    footerCursor = enabled[min(max(at + (key == .left ? -1 : 1), 0), enabled.count - 1)]
                case .confirm: activateFooter(cursor)
                case .down: break
                case .cancel, .back: onBack()
                case .active: if !isActive && canChooseActive { onChooseActive() }
                case .heal: onHeal()
                default: return false
                }
                return true
            }
            switch key {
            case .down where page != .moves || pokemon.moves.isEmpty || moveCursor == pokemon.moves.count - 1:
                footerCursor = 0
            case .up, .down:
                guard page == .moves, !pokemon.moves.isEmpty else { return false }
                moveCursor = min(max(moveCursor + (key == .up ? -1 : 1), 0), pokemon.moves.count - 1)
            case .confirm:
                guard page == .moves, pokemon.moves.indices.contains(moveCursor) else { return false }
                inspectedMove = pokemon.moves[moveCursor]
            case .cancel, .back: onBack()
            case .left, .right:
                let pages = SummaryPage.allCases
                let index = pages.firstIndex(of: page) ?? 0
                page = pages[min(max(index + (key == .left ? -1 : 1), 0), pages.count - 1)]
            case .active:
                if !isActive && canChooseActive { onChooseActive() }
            case .heal: onHeal()
            default: return false
            }
            return true
        }
        .onChange(of: pokemon.learning?.pending.first?.moveId) { _, _ in hidesLearning = false }
        .onChange(of: pokemon.moves.count) { _, count in moveCursor = min(moveCursor, max(0, count - 1)) }
        // Choosing the representative disables that button; keep focus on one that still works.
        .onChange(of: footerEnabled) { _, enabled in
            if let cursor = footerCursor, !enabled[cursor] { footerCursor = 1 }
        }
    }

    /// Back and heal are always available; the third button follows its own disabled state.
    private var footerEnabled: [Bool] {
        [true, true, onEvolve != nil ? canChooseActive : !isActive && canChooseActive]
    }

    private func activateFooter(_ index: Int) {
        guard footerEnabled.indices.contains(index), footerEnabled[index] else { return }
        switch index {
        case 0: onBack()
        case 1: onHeal()
        default: if let onEvolve { onEvolve() } else { onChooseActive() }
        }
    }

    private var experienceProgress: Double {
        let profile = pokemon.progression.profile
        if profile.level >= 100 || pokemon.progression.pendingEvolution != nil { return 1 }
        return min(1, max(0, Double(profile.experience - profile.level * 100) / 100))
    }

    private var summaryTable: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch page {
            case .condition:
                tableRow(L10n.t("성격"), NatureDisplayName.name(for: pokemon.serverStats?.nature))
                tableRow(L10n.t("특성"), pokemon.ability?.summary ?? L10n.t("기록 없음"))
                tableRow(L10n.t("상태"), (pokemon.hp == 0 ? L10n.t("기절") : pokemon.status?.displayName ?? L10n.t("정상")).localizedCapitalized)
                tableRow("HP", "\(pokemon.hp)/\(pokemon.maxHP)")
                HGSSHPBar(current: pokemon.hp, maximum: pokemon.maxHP).padding(6)
            case .stats:
                tableRow("HP", "\(pokemon.hp)/\(pokemon.maxHP)")
                HGSSHPBar(current: pokemon.hp, maximum: pokemon.maxHP).padding(.horizontal, 6).padding(.vertical, 2)
                ForEach(Array(["HP", L10n.t("공격"), L10n.t("방어"), L10n.t("특수공격"), L10n.t("특수방어"), L10n.t("스피드")].enumerated()).dropFirst(), id: \.offset) { index, title in
                    tableRow(title, statDescription(at: index))
                }
            case .moves:
                ForEach(pokemon.moves.indices, id: \.self) { slot in
                    let move = pokemon.moves[slot]
                    Button { moveCursor = slot; inspectedMove = move } label: {
                        tableRow(MoveDisplayName.name(for: move), "\(move.pp)/\(move.maxPP)  ▶")
                            .clipShape(HGSSFrame(radius: HGSS.Radius.control))
                            .overlay { HGSSFrame(radius: HGSS.Radius.control).stroke(moveCursor == slot ? HGSS.selection : .clear, lineWidth: 2) }
                    }.buttonStyle(.plain)
                }
            }
            if page == .condition {
                HStack(spacing: 6) {
                    Text("EXP").font(HGSS.font(12)).foregroundStyle(HGSS.ink)
                    Canvas { context, size in
                        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(HGSS.slate.opacity(0.25)))
                        let width = floor(size.width * experienceProgress / 2) * 2
                        context.fill(Path(CGRect(x: 0, y: 0, width: width, height: size.height)), with: .color(Color(red: 48 / 255, green: 112 / 255, blue: 224 / 255)))
                        context.fill(Path(CGRect(x: 0, y: 0, width: width, height: 2)), with: .color(Color(red: 128 / 255, green: 184 / 255, blue: 248 / 255)))
                    }
                    .frame(height: 8)
                    .accessibilityLabel(L10n.t("다음 레벨까지 경험치"))
                    .accessibilityValue(L10n.t("{experienceProgress}퍼센트", ["experienceProgress": "\(Int(experienceProgress * 100))"]))
                }
                .padding(6).background(.white)
            } else {
            Text(page == .stats ? L10n.t("개체값: {ivs}", ["ivs": pokemon.serverStats?.ivs.map(String.init).joined(separator: "/") ?? L10n.t("기록 없음")])
                                : L10n.t("↑↓ 기술 · Enter 설명"))
                .font(HGSS.text(.secondary)).foregroundStyle(HGSS.ink)
                .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                .background(.white)
            }
        }
        .padding(4)
    }

    private func tableRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 0) {
            Text(title).foregroundStyle(.white)
                .frame(width: HGSS.ds(58), height: HGSS.ds(14), alignment: .center)
                .background(HGSS.slate)
            Text(value).foregroundStyle(HGSS.ink).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .trailing).padding(.trailing, 6)
                .background(HGSS.paper)
        }
        .font(HGSS.text(.secondary))
        .overlay(alignment: .bottom) { Rectangle().fill(.white).frame(height: 2) }
    }


    private func statDescription(at index: Int) -> String {
        guard let stats = pokemon.serverStats, stats.values.indices.contains(index), stats.ivs.indices.contains(index) else {
            return index == 0 ? "\(pokemon.maxHP)" : "—"
        }
        return "\(stats.values[index])"
    }
}
