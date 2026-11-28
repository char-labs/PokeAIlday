import AppKit
import PetDomain
import SwiftUI

/// HGSS Pokémon summary on one DS screen per page (NARC a/1/6/2, palette 0): the info touch screen
/// (map 12), the "능력" top screen (map 19) and the "싸울 기술" touch screen (map 17). Coordinates are
/// DS pixels ×2, measured from the exported maps (docs/specs/2026-11-15-pc-storage.md keeps the method).
struct PartyPokemonSummaryView: View {
    let pokemon: GamePokemon
    let sprite: NSImage?
    let isActive: Bool
    let onBack: () -> Void
    let onHeal: () -> Void
    let onChooseActive: () -> Void
    let canChooseActive: Bool
    /// False where healing cannot happen (the battle entry screen shows healed copies): the button is left out.
    var showsHeal = true
    var spriteScale: CGFloat = 1
    var onLearn: ((Int, Int) -> Void)? = nil
    var learningFeedback: String? = nil
    var learningBusy = false
    var onLearningShown: (GameMove) -> Void = { _ in }
    /// The party shown in the six touch-screen slots; tapping one opens that Pokémon's summary.
    var party: [GamePokemon] = []
    var menuIcon: (String) -> NSImage? = { _ in nil }
    var onSelectPokemon: (UUID) -> Void = { _ in }
    @Environment(\.hgssAssetBundle) private var bundle
    @State private var hidesLearning = false
    @State private var inspectedMove: GameMove?
    @State private var moveCursor = 0
    /// Arrow-key focus on the touch-screen buttons (0 Cancel, 1 heal, 2 representative).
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

        /// The red/blue header strip text of the original page.
        var heading: String {
            switch self {
            case .condition: L10n.t("포켓몬 정보")
            case .stats: L10n.t("능력")
            case .moves: L10n.t("싸울 기술")
            }
        }

        var artwork: String {
            switch self {
            case .condition: "summary-info-tabs"
            case .stats: "summary-learn-info"
            case .moves: "summary-moves-tabs"
            }
        }
    }

    static let ink = Color(red: 90 / 255, green: 90 / 255, blue: 107 / 255)
    static let inkShadow = Color(red: 165 / 255, green: 165 / 255, blue: 173 / 255)
    static let labelShadow = Color(red: 74 / 255, green: 82 / 255, blue: 99 / 255)
    static let raised = Color(red: 1, green: 140 / 255, blue: 132 / 255)
    static let lowered = Color(red: 123 / 255, green: 181 / 255, blue: 1)
    static let cursor = Color(red: 239 / 255, green: 33 / 255, blue: 33 / 255)
    private static let male = Color(red: 49 / 255, green: 123 / 255, blue: 214 / 255)
    private static let female = Color(red: 239 / 255, green: 82 / 255, blue: 74 / 255)

    // Touch-screen geometry (pt).
    static let tabs = [CGRect(x: 8, y: 334, width: 80, height: 46), CGRect(x: 102, y: 334, width: 84, height: 46),
                       CGRect(x: 200, y: 334, width: 80, height: 46)]
    static let cancel = CGRect(x: 380, y: 330, width: 120, height: 48)
    static let heal = CGRect(x: 320, y: 288, width: 80, height: 36)
    static let representative = CGRect(x: 408, y: 288, width: 80, height: 36)
    static func partySlot(_ index: Int) -> CGRect {
        CGRect(x: index % 2 == 0 ? 328 : 408, y: CGFloat(index % 2 == 0 ? 80 : 96) + CGFloat(index / 2) * 64, width: 76, height: 58)
    }
    static func moveRow(_ index: Int) -> CGRect { CGRect(x: 14, y: 14 + CGFloat(index) * 64, width: 248, height: 64) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            artwork(page.artwork, width: 512, height: 384)
            heading
            switch page {
            case .condition: infoPage
            case .stats: statsPage
            case .moves: movesPage
            }
            if page != .stats { touchScreenControls }
        }
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height, alignment: .topLeading)
        .clipped()
        .background(HGSS.paper)
        .font(HGSS.text())
        .foregroundStyle(Self.ink)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("{pokemon} 상태", ["pokemon": PokemonDisplayName.name(of: pokemon)]))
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
                    let order = [1, 2, 0].filter { footerEnabled[$0] }
                    let at = order.firstIndex(of: cursor) ?? 0
                    footerCursor = order[min(max(at + (key == .left ? -1 : 1), 0), order.count - 1)]
                case .confirm: activateFooter(cursor)
                case .down: break
                case .cancel, .back: onBack()
                case .active: if !isActive && canChooseActive { onChooseActive() }
                case .heal: if showsHeal { onHeal() }
                default: return false
                }
                return true
            }
            switch key {
            case .up, .down:
                switch Self.verticalStep(key, page: page, partyIDs: party.prefix(6).map(\.id), current: pokemon.id,
                                         moveCursor: moveCursor, moveCount: pokemon.moves.count) {
                case .pokemon(let id): onSelectPokemon(id)
                case .moveCursor(let index): moveCursor = index
                case .footer: footerCursor = 0
                case .none: break
                }
            case .confirm:
                guard page == .moves, pokemon.moves.indices.contains(moveCursor) else { return false }
                inspectedMove = pokemon.moves[moveCursor]
            case .cancel, .back: onBack()
            case .left, .right: turnPage(key == .left ? -1 : 1)
            case .active:
                if !isActive && canChooseActive { onChooseActive() }
            case .heal: if showsHeal { onHeal() }
            default: return false
            }
            return true
        }
        .onChange(of: pokemon.learning?.pending.first?.moveId) { _, _ in hidesLearning = false }
        .onChange(of: pokemon.moves.count) { _, count in moveCursor = min(moveCursor, max(0, count - 1)) }
        // Choosing the representative disables that button; keep focus on one that still works.
        .onChange(of: footerEnabled) { _, enabled in
            if let cursor = footerCursor, !enabled[cursor] { footerCursor = showsHeal ? 1 : 0 }
        }
    }

    enum VerticalStep: Equatable { case pokemon(UUID), moveCursor(Int), footer, none }

    /// Up/down on the summary. The moves page moves its cursor and leaves the last move for the button row;
    /// the other pages walk the party as in the original, and past the last Pokémon the condition page reaches the buttons.
    static func verticalStep(_ key: GameKey, page: SummaryPage, partyIDs: [UUID], current: UUID,
                             moveCursor: Int, moveCount: Int) -> VerticalStep {
        let delta = key == .up ? -1 : 1
        if page == .moves {
            if key == .down, moveCount == 0 || moveCursor == moveCount - 1 { return .footer }
            return moveCount == 0 ? .none : .moveCursor(min(max(moveCursor + delta, 0), moveCount - 1))
        }
        let next = (partyIDs.firstIndex(of: current) ?? partyIDs.count) + delta
        if partyIDs.indices.contains(next) { return .pokemon(partyIDs[next]) }
        return key == .down && page == .condition ? .footer : .none
    }

    // MARK: - Shared pieces

    /// Header strip DS (152…247, 8…23). The top-screen page adds the original ▶▶ page arrows as buttons.
    private var heading: some View {
        HStack(spacing: 0) {
            label(page.heading, color: .white, shadow: Self.labelShadow)
            Spacer(minLength: 0)
            if page == .stats {
                Button { turnPage(-1) } label: { Text("◀").font(HGSS.text(.secondary)).frame(width: 28, height: 32) }
                    .buttonStyle(.plain).help(L10n.t("← 이전 페이지"))
                Button { turnPage(1) } label: { Text("▶").font(HGSS.text(.secondary)).frame(width: 28, height: 32) }
                    .buttonStyle(.plain).help(L10n.t("→ 다음 페이지"))
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 12)
        .frame(width: 192, height: 32)
        .offset(x: 304, y: 16)
    }

    private func label(_ text: String, color: Color = Self.ink, shadow: Color = Self.inkShadow,
                       font: Font = HGSS.text()) -> some View {
        Text(text).font(font).foregroundStyle(color).hgssFit(minimumScale: HGSS.Fit.tight)
            .shadow(color: shadow, radius: 0, x: 2, y: 2)
    }

    private func cell(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat = 30,
                      alignment: Alignment = .leading, light: Bool = false) -> some View {
        label(text, color: light ? .white : Self.ink, shadow: light ? Self.labelShadow : Self.inkShadow)
            .padding(.horizontal, 8)
            .frame(width: width, height: height, alignment: alignment)
            .offset(x: x, y: y)
    }

    @ViewBuilder private func artwork(_ name: String, width: CGFloat, height: CGFloat) -> some View {
        if let image = Self.image(name, bundle: bundle) {
            Image(nsImage: image).resizable().interpolation(.none).frame(width: width, height: height)
        } else {
            Color.clear.frame(width: width, height: height)
        }
    }

    static func image(_ name: String, bundle: Bundle) -> NSImage? {
        for directory in ["HGSSSummaryArtwork", "HGSSBoxArtwork"] {
            if let url = bundle.url(forResource: name, withExtension: "png", subdirectory: directory) { return NSImage(contentsOf: url) }
        }
        return bundle.url(forResource: name, withExtension: "png").flatMap(NSImage.init(contentsOf:))
    }

    private func typeIcon(_ type: String) -> some View {
        artwork("pc-type-\(type)\(GameText.isTranslated() ? "" : "-ko")", width: 64, height: 32)
            .accessibilityLabel(PokemonTypeName.name(for: type) ?? type)
    }

    /// One fill row inside an original bar frame, HGSS-style: a lighter top line over the main colour.
    private func barFill(_ ratio: Double, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, colors: (Color, Color)) -> some View {
        let filled = (width / 2 * min(1, max(0, ratio))).rounded(.up) * 2
        return VStack(spacing: 0) {
            colors.0.frame(height: 2)
            colors.1
        }
        .frame(width: ratio > 0 ? max(2, filled) : 0, height: height)
        .offset(x: x, y: y)
    }

    private func turnPage(_ step: Int) {
        let pages = SummaryPage.allCases
        let index = pages.firstIndex(of: page) ?? 0
        page = pages[min(max(index + step, 0), pages.count - 1)]
        footerCursor = nil
    }

    // MARK: - 포켓몬 정보 (map 12)

    private var statusText: String {
        (pokemon.hp == 0 ? L10n.t("기절") : pokemon.status?.displayName ?? L10n.t("정상")).localizedCapitalized
    }

    private var experienceProgress: Double {
        let profile = pokemon.progression.profile
        // Lv.100 earns no EXP: empty like the battle HUD and nameplate; a waiting evolution shows full.
        if profile.level >= 100 { return 0 }
        if pokemon.progression.pendingEvolution != nil { return 1 }
        return min(1, max(0, Double(profile.experience - profile.level * 100) / 100))
    }

    private var experienceToNext: Int {
        let profile = pokemon.progression.profile
        return profile.level >= 100 ? 0 : max(0, (profile.level + 1) * 100 - profile.experience)
    }

    private var infoPage: some View {
        let dex = KantoSpecies.species(named: pokemon.name).map { String(format: "%03d", $0.dexNumber) } ?? "---"
        let rows: [(String, String?)] = [
            (L10n.t("도감 No."), dex),
            (L10n.t("이름"), PokemonDisplayName.name(for: pokemon.name)),
            (L10n.t("타입"), nil),
            (L10n.t("성격"), NatureDisplayName.name(for: pokemon.serverStats?.nature)),
            (L10n.t("상태"), statusText),
        ]
        return ZStack(alignment: .topLeading) {
            ForEach(rows.indices, id: \.self) { index in
                let y = 16 + CGFloat(index) * 32
                cell(rows[index].0, x: 8, y: y, width: 136, light: true)
                if let value = rows[index].1 {
                    cell(value, x: 148, y: y, width: 136)
                } else {
                    HStack(spacing: 4) { ForEach(pokemon.speciesTypes, id: \.self) { typeIcon($0) } }
                        .frame(width: 136, height: 32, alignment: .leading).padding(.leading, 6).offset(x: 148, y: y - 1)
                }
            }
            cell(L10n.t("경험치"), x: 8, y: 176, width: 276, light: true)
            cell("\(pokemon.progression.profile.experience)", x: 138, y: 208, width: 146, alignment: .trailing)
            cell(L10n.t("다음 레벨까지"), x: 8, y: 240, width: 276, light: true)
            cell("\(experienceToNext)", x: 138, y: 272, width: 146, alignment: .trailing)
            barFill(experienceProgress, x: 144, y: 310, width: 128, height: 4,
                    colors: (Color(red: 115 / 255, green: 222 / 255, blue: 1), Color(red: 49 / 255, green: 165 / 255, blue: 231 / 255)))
                .accessibilityLabel(L10n.t("다음 레벨까지 경험치"))
                .accessibilityValue(L10n.t("{experienceProgress}퍼센트", ["experienceProgress": "\(Int(experienceProgress * 100))"]))
        }
    }

    // MARK: - 능력 (map 19)

    private func statText(_ index: Int) -> String {
        guard let values = pokemon.serverStats?.values, values.indices.contains(index) else { return index == 0 ? "\(pokemon.maxHP)" : "—" }
        return "\(values[index])"
    }

    private var hpColors: (Color, Color) {
        if pokemon.hp * 5 <= pokemon.maxHP { return (Color(red: 1, green: 115 / 255, blue: 90 / 255), Color(red: 222 / 255, green: 57 / 255, blue: 41 / 255)) }
        if pokemon.hp * 2 <= pokemon.maxHP { return (Color(red: 1, green: 231 / 255, blue: 66 / 255), Color(red: 222 / 255, green: 173 / 255, blue: 8 / 255)) }
        return (Color(red: 115 / 255, green: 1, blue: 173 / 255), Color(red: 24 / 255, green: 198 / 255, blue: 82 / 255))
    }

    private var abilityDescription: String { pokemon.ability?.localizedDescription ?? "" }

    private var statsPage: some View {
        let effect = pokemon.natureStatEffect
        let titles = [L10n.t("공격"), L10n.t("방어"), L10n.t("특수공격"), L10n.t("특수방어"), L10n.t("스피드")]
        return ZStack(alignment: .topLeading) {
            cell("HP", x: 40, y: 48, width: 112, alignment: .center, light: true)
            cell("\(pokemon.hp)/\(pokemon.maxHP)", x: 156, y: 48, width: 130, alignment: .trailing)
            barFill(Double(pokemon.hp) / Double(max(1, pokemon.maxHP)), x: 160, y: 84, width: 96, height: 6, colors: hpColors)
            ForEach(titles.indices, id: \.self) { index in
                let stat = index + 1
                let y = 96 + CGFloat(index) * 32
                let tint = effect?.raised == stat ? Self.raised : effect?.lowered == stat ? Self.lowered : .white
                // HGSS colours the stat the nature raises red and the one it lowers blue.
                label(titles[index], color: tint, shadow: Self.labelShadow).padding(.horizontal, 8)
                    .frame(width: 112, height: 30, alignment: .leading).offset(x: 40, y: y)
                cell(statText(stat), x: 156, y: y, width: 130, alignment: .trailing)
            }
            cell(L10n.t("특성"), x: 0, y: 272, width: 132, light: true)
            cell(pokemon.ability?.localizedName ?? L10n.t("기록 없음"), x: 138, y: 272, width: 156)
            Text(abilityDescription)
                .font(HGSS.text()).foregroundStyle(Self.ink).shadow(color: Self.inkShadow, radius: 0, x: 2, y: 2)
                .lineSpacing(6).hgssFit(lines: 2)
                .frame(width: 276, height: 64, alignment: .topLeading).offset(x: 12, y: 306)
            // Name plate DS (157…255, 31…60): ball, name and gender over the Lv. line.
            HStack(spacing: 6) {
                HGSSBallMark(pixelScale: 2).frame(width: 24, height: 24)
                label(PokemonDisplayName.markedName(of: pokemon), color: .white, shadow: Self.labelShadow)
                Spacer(minLength: 0)
                if pokemon.gender != .genderless {
                    Text(pokemon.gender == .female ? "♀" : "♂").font(HGSS.text())
                        .foregroundStyle(pokemon.gender == .female ? Self.female : Self.male)
                }
            }
            .padding(.horizontal, 8).frame(width: 196, height: 32).offset(x: 316, y: 62)
            HStack(alignment: .lastTextBaseline, spacing: 0) {
                Text("Lv.").font(HGSS.text(.secondary))
                Text("\(pokemon.progression.profile.level)").font(HGSS.text())
            }
            .foregroundStyle(Self.ink).shadow(color: Self.inkShadow, radius: 0, x: 2, y: 2)
            .frame(width: 180, height: 26, alignment: .leading).offset(x: 328, y: 96)
            if let sprite {
                Image(nsImage: sprite).resizable().interpolation(.none).scaledToFit()
                    .frame(width: 160, height: 160).scaleEffect(spriteScale)
                    .saturation(pokemon.hp == 0 ? 0 : 1)
                    .position(x: 398, y: 212).accessibilityHidden(true)
            }
            Text("●▲■♥★◆").font(HGSS.text(.secondary)).foregroundStyle(Color(red: 173 / 255, green: 181 / 255, blue: 189 / 255))
                .fixedSize().frame(width: 124, height: 20, alignment: .trailing).offset(x: 366, y: 290)
            label(L10n.t("지닌 물건"), color: .white, shadow: Self.labelShadow)
                .frame(width: 180, height: 32, alignment: .leading).offset(x: 328, y: 316)
            label(pokemon.heldItemDisplayName ?? L10n.t("없음"))
                .frame(width: 180, height: 30, alignment: .leading).offset(x: 328, y: 352)
        }
    }

    // MARK: - 싸울 기술 (map 17)

    private var movesPage: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<4, id: \.self) { slot in
                let row = Self.moveRow(slot)
                let move = pokemon.moves.indices.contains(slot) ? pokemon.moves[slot] : nil
                Button {
                    guard let move else { return }
                    moveCursor = slot; inspectedMove = move
                } label: {
                    ZStack(alignment: .topLeading) {
                        if let move {
                            typeIcon(MoveInformation.find(move)?.type ?? move.type ?? "normal").offset(x: 4, y: 0)
                            label(MoveDisplayName.name(for: move)).frame(width: 166, height: 30, alignment: .leading).offset(x: 72, y: 2)
                            label("PP").offset(x: 98, y: 36)
                            label("\(move.pp)/\(move.maxPP)").frame(width: 92, height: 30, alignment: .trailing).offset(x: 146, y: 34)
                        } else {
                            label("—").offset(x: 72, y: 2)
                            label("PP").offset(x: 98, y: 36)
                            label("--").frame(width: 92, height: 30, alignment: .trailing).offset(x: 146, y: 34)
                        }
                    }
                    .frame(width: row.width, height: row.height, alignment: .topLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(move == nil)
                .offset(x: row.minX, y: row.minY)
                .accessibilityLabel(move.map { "\(MoveDisplayName.name(for: $0)), PP \($0.pp)/\($0.maxPP)" } ?? "—")
                .accessibilityAddTraits(moveCursor == slot ? .isSelected : [])
            }
            if footerCursor == nil, !pokemon.moves.isEmpty {
                let row = Self.moveRow(moveCursor)
                RoundedRectangle(cornerRadius: 4).stroke(Self.cursor, lineWidth: 4)
                    .frame(width: row.width, height: row.height).offset(x: row.minX, y: row.minY)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    // MARK: - Touch screen: page tabs, party slots, actions and Cancel

    private var touchScreenControls: some View {
        ZStack(alignment: .topLeading) {
            // Tabs: info (PC), moves (ball). The app has no ribbons, so the artwork's ribbon tab is painted over.
            Color(red: 230 / 255, green: 239 / 255, blue: 239 / 255).frame(width: 88, height: 50).offset(x: 196, y: 332)
                .accessibilityHidden(true)
            tabButton(.condition, rect: Self.tabs[0])
            tabButton(.moves, rect: Self.tabs[1])
            ForEach(Array(party.prefix(6).enumerated()), id: \.element.id) { index, member in
                let slot = Self.partySlot(index)
                Button { if member.id != pokemon.id { onSelectPokemon(member.id) } } label: {
                    Group {
                        if let icon = menuIcon(member.name) {
                            Image(nsImage: icon).resizable().interpolation(.none).frame(width: 64, height: 64)
                                .saturation(member.hp == 0 ? 0 : 1)
                        }
                    }
                    .frame(width: slot.width, height: slot.height).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay {
                    if member.id == pokemon.id { Rectangle().stroke(Self.cursor, lineWidth: 4).padding(-2) }
                }
                .offset(x: slot.minX, y: slot.minY)
                .accessibilityLabel(PokemonDisplayName.name(of: member))
                .accessibilityAddTraits(member.id == pokemon.id ? .isSelected : [])
            }
            if showsHeal {
                actionButton(L10n.t("회복"), rect: Self.heal, index: 1, action: onHeal)
                    .help(L10n.t("회복 도구"))
            }
            actionButton(isActive ? L10n.t("대표 중") : L10n.t("대표로"), rect: Self.representative, index: 2, action: onChooseActive)
                .disabled(isActive || !canChooseActive)
                .help(isActive ? L10n.t("현재 대표 펫") : L10n.t("대표 펫으로 변경"))
            Button(action: onBack) {
                label(L10n.t("취소"), color: .white, shadow: Color(red: 41 / 255, green: 90 / 255, blue: 165 / 255))
                    .frame(width: Self.cancel.width, height: Self.cancel.height - 6).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay { if footerCursor == 0 { focusRing } }
            .offset(x: Self.cancel.minX, y: Self.cancel.minY)
            .help(L10n.t("포켓몬으로"))
        }
    }

    private var focusRing: some View {
        RoundedRectangle(cornerRadius: 4).stroke(Self.cursor, lineWidth: 4).padding(-2).allowsHitTesting(false)
    }

    private func tabButton(_ target: SummaryPage, rect: CGRect) -> some View {
        Button { page = target; footerCursor = nil } label: {
            Color.clear.frame(width: rect.width, height: rect.height).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: rect.minX, y: rect.minY)
        .accessibilityLabel(target.title)
        .accessibilityAddTraits(page == target ? .isSelected : [])
    }

    private func actionButton(_ title: String, rect: CGRect, index: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label(title, font: HGSS.text(.secondary))
                .padding(.horizontal, HGSS.Metrics.buttonLabelInset)
                .frame(width: rect.width, height: rect.height)
                .background { nineSlice("pc-button", inset: 8) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(footerEnabled[index] ? 1 : 0.5)
        .overlay { if footerCursor == index { focusRing } }
        .offset(x: rect.minX, y: rect.minY)
    }

    @ViewBuilder private func nineSlice(_ name: String, inset: CGFloat) -> some View {
        if let image = Self.image(name, bundle: bundle)?.copy() as? NSImage {
            let _ = image.size = NSSize(width: image.size.width * 2, height: image.size.height * 2)
            Image(nsImage: image)
                .resizable(capInsets: EdgeInsets(top: inset * 2, leading: inset * 2, bottom: inset * 2, trailing: inset * 2))
                .interpolation(.none)
        } else {
            Color(red: 230 / 255, green: 230 / 255, blue: 230 / 255)
        }
    }

    /// Back is always available, heal wherever it is shown; the third button follows its own disabled state.
    private var footerEnabled: [Bool] {
        [true, showsHeal, !isActive && canChooseActive]
    }

    private func activateFooter(_ index: Int) {
        guard footerEnabled.indices.contains(index), footerEnabled[index] else { return }
        switch index {
        case 0: onBack()
        case 1: onHeal()
        default: onChooseActive()
        }
    }
}
