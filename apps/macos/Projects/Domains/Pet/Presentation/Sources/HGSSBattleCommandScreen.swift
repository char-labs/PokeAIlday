import PetDomain
import SwiftUI

/// One lower Nintendo DS screen: 256×192 logical pixels at the shared 2× point scale.
struct HGSSBattleCommandScreen: View {
    enum Mode {
        case main, moves, pendingEncounter, waiting, takeover, linkWaiting
        /// No battle yet: the only command opens the main menu.
        case idle
        /// After a gym victory: return to the gym list, or open the main menu.
        case badgeAwarded
    }

    let mode: Mode
    var moves: [GameMove] = []
    var struggleAvailable: Bool? = nil
    var trainerBattle = false
    var selectedIndex = 0
    var partyCount = 1
    /// Wild battles have no opponent party row. Supply a count only for a known trainer party.
    var opponentPartyCount: Int? = nil
    var canAct = true
    var canFight = true
    var canRun = true
    /// False while a move holds the Pokémon in a nearby battle (HGSS offers no switch then).
    var canSwitch = true
    var runDisabledReason: String? = nil
    var runTitle = L10n.t("도망")
    var partyHelp = L10n.t("포켓몬 정보 확인 · 교대 불가")
    var unavailableMoveReason: String? = nil
    var message: String? = nil
    var onFight: () -> Void = {}
    var onBag: () -> Void = {}
    var onRun: () -> Void = {}
    var onParty: () -> Void = {}
    var onStart: () -> Void = {}
    var onTakeControl: () -> Void = {}
    /// -1 represents Struggle; regular slots preserve their server move index.
    var onMove: (Int) -> Void = { _ in }
    var onCancel: () -> Void = {}

    private let red = Color(red: 0.84, green: 0.16, blue: 0.20)
    private let yellow = Color(red: 0.94, green: 0.68, blue: 0.16)
    private let blue = Color(red: 0.21, green: 0.53, blue: 0.77)
    private let green = Color(red: 0.36, green: 0.66, blue: 0.27)

    var body: some View {
        ZStack(alignment: .topLeading) {
            HGSSCommandBackdrop()
            partyRows
                .frame(width: 480, height: 28)
                .offset(x: 16, y: 12)
            if mode == .moves { moveCommands } else { mainCommands }
        }
        .frame(width: 512, height: 384)
        .clipped()
        .font(HGSS.text())
        .foregroundStyle(HGSS.ink)
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("배틀 명령"))
    }

    private var partyRows: some View {
        HStack {
            partyRow(count: partyCount, label: L10n.t("내 파티"))
            Spacer(minLength: 24)
            if let opponentPartyCount {
                partyRow(count: opponentPartyCount, label: L10n.t("상대 파티"))
            }
        }
    }

    private func partyRow(count: Int, label: String) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<6, id: \.self) { index in
                if index < max(0, min(6, count)) {
                    HGSSBallMark(pixelScale: 2)
                } else {
                    Rectangle()
                        .fill(Color(red: 0.68, green: 0.71, blue: 0.68))
                        .frame(width: 12, height: 4)
                        .frame(width: 20, height: 20)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("{label} {count}마리", ["label": label, "count": "\(max(0, min(6, count)))"]))
    }

    private var mainCommands: some View {
        ZStack(alignment: .topLeading) {
            Button(action: primaryAction) {
                HStack(spacing: 12) {
                    if [.main, .pendingEncounter, .idle, .badgeAwarded].contains(mode) {
                        HGSSBallMark(pixelScale: 3)
                    }
                    Text(primaryTitle)
                        .font(HGSS.font(mode == .takeover ? 22 : 32, bold: true))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                .frame(width: 376, height: 144)
            }
            .buttonStyle(HGSSCommandButtonStyle(color: red, selected: selectedIndex == 0))
            .disabled(!canAct || (mode == .main && !canFight) || mode == .waiting || mode == .linkWaiting)
            .frame(width: 392, height: 160)
            .offset(x: 60, y: mode == .idle ? 112 : 68)

            if mode == .badgeAwarded {
                actionButton(L10n.t("메뉴"), color: blue, index: 1, enabled: true, action: onCancel)
                    .offset(x: 180, y: 270)
            } else if mode != .idle {
            HStack(spacing: 12) {
                actionButton(L10n.t("가방"), color: yellow, index: 1, enabled: mode == .main, action: onBag)
                actionButton(runTitle, color: blue, index: mode == .pendingEncounter ? 1 : 2,
                    enabled: (mode == .main || mode == .pendingEncounter || mode == .linkWaiting) && canRun, action: onRun)
                    .help(canRun ? (runTitle == L10n.t("포기") ? L10n.t("관장전을 포기하고 패배로 종료합니다") : L10n.t("배틀에서 도망을 시도합니다")) : runDisabledReason ?? L10n.t("현재 배틀에서는 도망칠 수 없습니다"))
                actionButton(L10n.t("포켓몬"), color: green, index: 3, enabled: mode == .main && canSwitch, action: onParty)
                    .help(partyHelp)
            }
            .frame(width: 480, height: 76)
            .offset(x: 16, y: 270)
            }

            Text(footerText)
                .font(HGSS.text(.secondary))
                .lineLimit(1)
                .frame(width: 480, height: 24, alignment: .center)
                .offset(x: 16, y: 354)
        }
    }

    private func actionButton(
        _ title: String, color: Color, index: Int, enabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(HGSS.text())
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(HGSSCommandButtonStyle(color: color, selected: selectedIndex == index && [.main, .pendingEncounter, .badgeAwarded, .linkWaiting].contains(mode), darkLettering: title == L10n.t("가방")))
        .frame(width: 152, height: 76)
        .disabled(!canAct || !enabled)
    }

    private var primaryTitle: String {
        switch mode {
        case .main: L10n.t("싸운다")
        case .moves: L10n.t("기술")
        case .pendingEncounter: L10n.t("배틀 시작")
        case .waiting: L10n.t("기다리는 중")
        case .takeover: L10n.t("이 Mac에서 이어하기")
        case .linkWaiting: L10n.t("통신 대기")
        case .idle: L10n.t("메뉴")
        case .badgeAwarded: L10n.t("관장 선택")
        }
    }

    private var footerText: String {
        if let message, !message.isEmpty { return message }
        switch mode {
        case .main: return L10n.t("방향키 · Enter 선택")
        case .moves: return L10n.t("사용할 기술을 선택하세요")
        case .pendingEncounter: return L10n.t("야생 포켓몬과 배틀할까요?")
        case .waiting: return L10n.t("잠시 기다려 주세요")
        case .takeover: return L10n.t("다른 기기에서 배틀 중입니다")
        case .linkWaiting: return L10n.t("통신 상대를 기다리고 있습니다")
        case .idle: return L10n.t("Enter · Esc 메뉴")
        case .badgeAwarded: return L10n.t("Enter 관장 선택 · Esc 메뉴")
        }
    }

    private func isExecutable(_ move: GameMove) -> Bool { trainerBattle ? GymMoveEligibility.isExecutable(move) : move.supported != false }

    private var offersStruggle: Bool { struggleAvailable ?? (!moves.isEmpty && moves.allSatisfy { $0.pp <= 0 }) }

    private func primaryAction() {
        switch mode {
        case .main: onFight()
        case .pendingEncounter: onStart()
        case .takeover: onTakeControl()
        case .idle: onCancel()
        case .badgeAwarded: onStart()
        case .moves, .waiting, .linkWaiting: break
        }
    }

    private var moveCommands: some View {
        VStack(spacing: 12) {
            VStack(spacing: 12) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 16) {
                        ForEach(0..<2, id: \.self) { column in
                            moveButton(at: row * 2 + column)
                        }
                    }
                }
            }
            .frame(width: 480, height: 236)

            HStack(spacing: 12) {
                if offersStruggle {
                    Button { onMove(-1) } label: {
                        Text(L10n.t("발버둥")).font(HGSS.text()).frame(maxWidth: .infinity, minHeight: 52)
                    }
                        .buttonStyle(HGSSCommandButtonStyle(color: red, selected: selectedIndex == moves.count))
                        .disabled(!canAct || !canFight)
                } else {
                    Text(moveHelp)
                        .font(HGSS.text(.secondary))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(action: onCancel) {
                    Text(L10n.t("취소")).font(HGSS.text()).frame(width: 132, height: 52)
                }
                    .buttonStyle(HGSSCommandButtonStyle(color: blue,
                        selected: selectedIndex == moves.count + (offersStruggle ? 1 : 0)))
            }
            .frame(width: 480, height: 68)
        }
        .frame(width: 480, height: 316)
        .offset(x: 16, y: 52)
    }

    @ViewBuilder private func moveButton(at index: Int) -> some View {
        if moves.indices.contains(index) {
            let move = moves[index]
            Button { onMove(index) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(MoveDisplayName.name(for: move))
                        .font(HGSS.text())
                        .lineLimit(2)
                        .frame(width: 192, height: 44, alignment: .center)
                    HStack(spacing: 4) {
                        Text(typeName(move.type))
                        Spacer(minLength: 0)
                        Text("PP \(max(0, move.pp))/\(max(0, move.maxPP))")
                    }
                    .font(HGSS.text(.secondary))
                    .lineLimit(1)
                    .frame(width: 192, height: 22)
                }
                .frame(width: 192, height: 72)
                .frame(width: 232, height: 112)
            }
            .buttonStyle(HGSSCommandButtonStyle(color: typeColor(move.type), selected: selectedIndex == index, darkLettering: true))
            .disabled(!canAct || !canFight || move.pp <= 0 || !isExecutable(move))
            .help(!isExecutable(move) ? unavailableMoveReason ?? L10n.t("배틀에서 사용할 수 없는 기술입니다") : move.pp <= 0 ? L10n.t("PP가 부족합니다") : MoveDisplayName.name(for: move))
        } else {
            Text("—")
                .font(HGSS.text())
                .frame(width: 232, height: 112)
                .background(Color(white: 0.86))
                .overlay { HGSSFrame(radius: HGSS.Radius.control, insetAmount: 2).stroke(Color(white: 0.60), lineWidth: 2) }
                .accessibilityLabel(L10n.t("기술 없음"))
        }
    }

    private var moveHelp: String {
        if let message, !message.isEmpty { return message }
        guard moves.indices.contains(selectedIndex) else { return L10n.t("B · Esc 취소") }
        let move = moves[selectedIndex]
        if !isExecutable(move) { return unavailableMoveReason ?? L10n.t("배틀에서 사용할 수 없는 기술입니다") }
        if move.pp <= 0 { return L10n.t("PP가 부족합니다") }
        return L10n.t("{move} · B / Esc 취소", ["move": typeName(move.type)])
    }

    private func typeName(_ type: String?) -> String {
        guard let type else { return L10n.t("타입 —") }
        return PokemonTypeName.name(for: type) ?? type
    }

    private func typeColor(_ type: String?) -> Color {
        switch type?.lowercased() {
        case "fire": Color(red: 0.91, green: 0.43, blue: 0.24)
        case "water": Color(red: 0.35, green: 0.61, blue: 0.83)
        case "grass": Color(red: 0.43, green: 0.69, blue: 0.29)
        case "electric": Color(red: 0.92, green: 0.72, blue: 0.20)
        case "ice": Color(red: 0.48, green: 0.77, blue: 0.81)
        case "fighting": Color(red: 0.74, green: 0.38, blue: 0.29)
        case "poison": Color(red: 0.64, green: 0.39, blue: 0.68)
        case "ground": Color(red: 0.74, green: 0.61, blue: 0.36)
        case "flying": Color(red: 0.57, green: 0.61, blue: 0.83)
        case "psychic": Color(red: 0.85, green: 0.39, blue: 0.55)
        case "bug": Color(red: 0.62, green: 0.68, blue: 0.26)
        case "rock": Color(red: 0.67, green: 0.61, blue: 0.38)
        case "ghost": Color(red: 0.49, green: 0.43, blue: 0.67)
        case "dragon": Color(red: 0.47, green: 0.41, blue: 0.77)
        case "dark": Color(red: 0.43, green: 0.39, blue: 0.36)
        case "steel": Color(red: 0.61, green: 0.65, blue: 0.69)
        default: Color(red: 0.65, green: 0.64, blue: 0.55)
        }
    }
}

private struct HGSSCommandButtonStyle: ButtonStyle {
    let color: Color
    var selected = false
    var darkLettering = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? (darkLettering ? HGSS.ink : Color.white) : Color(white: 0.43))
            .background {
                ZStack(alignment: .top) {
                    isEnabled ? color : Color(white: 0.78)
                    Color.black.opacity(isEnabled ? 0.14 : 0.04)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.top, 28)
                    Color.white.opacity(0.26).frame(height: 8).padding(.horizontal, 8).padding(.top, 4)
                }
                .clipShape(HGSSFrame(radius: HGSS.Radius.control, insetAmount: 2))
            }
            .overlay { HGSSFrame(radius: HGSS.Radius.control, insetAmount: 2).stroke(Color(white: 0.25), lineWidth: 4) }
            .overlay { HGSSFrame(radius: HGSS.Radius.control, insetAmount: 2).stroke(Color.white.opacity(0.7), lineWidth: 2).padding(6) }
            .overlay {
                if selected && isEnabled {
                    HGSSFrame(radius: HGSS.Radius.control, insetAmount: 2).stroke(Color.white, lineWidth: 4).padding(10)
                }
            }
            .offset(y: configuration.isPressed && isEnabled ? 2 : 0)
            .contentShape(Rectangle())
    }
}

private struct HGSSCommandBackdrop: View {
    var body: some View {
        Canvas { context, _ in
            context.fill(Path(CGRect(x: 0, y: 0, width: 512, height: 384)), with: .color(Color(white: 0.97)))
            for y in stride(from: 0, to: 384, by: 8) {
                context.fill(Path(CGRect(x: 0, y: CGFloat(y), width: 512, height: 2)), with: .color(Color(white: 0.91)))
            }
            for y in -28...28 {
                for x in -28...28 {
                    let distance = x * x + y * y
                    let ring = distance >= 23 * 23 && distance <= 27 * 27
                    let middle = abs(y) <= 2 && abs(x) <= 24
                    let center = distance <= 7 * 7
                    if ring || middle || center {
                        let rect = CGRect(x: CGFloat(256 + x * 4), y: CGFloat(180 + y * 4), width: 4, height: 4)
                        context.fill(Path(rect), with: .color(Color(white: 0.87)))
                    }
                }
            }
        }
        .frame(width: 512, height: 384)
        .accessibilityHidden(true)
    }
}
