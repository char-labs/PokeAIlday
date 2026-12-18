import AppKit
import PetDomain
import SwiftUI

/// After beating Red: the other region's open case on a snowy summit at dusk, its three balls, and a gift ribbon
/// (spec 2026-12-18-starter-briefcase-redesign "레드 보상", concept 5-reward.png).
@MainActor
struct RedRewardView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReducedMotion
    @State private var state: RedRewardState
    @State private var motionStart = Date()
    @State private var laterFocused = false
    let snapshotElapsed: TimeInterval?
    let motionOverride: Bool?
    let sprite: @MainActor (String) -> NSImage?
    /// Claims the species and saves; the result says where it went (or that nothing was received). Nil while another
    /// game command is still saving: the question stays and 예 can be pressed again.
    let onClaim: (String) -> RedRewardResult?
    let onLater: () -> Void
    let onClose: (RedRewardResult) -> Void
    private var reducedMotion: Bool { motionOverride ?? systemReducedMotion }

    /// Seconds the light and confetti take to rise around the chosen ball (spec "레드 보상 볼").
    static let riseDuration: TimeInterval = 0.8

    init(initialState: RedRewardState, snapshotElapsed: TimeInterval? = nil, reducedMotion: Bool? = nil,
         sprite: @escaping @MainActor (String) -> NSImage? = { HGSSBattleSpriteStore.image(name: $0, back: false) },
         onClaim: @escaping (String) -> RedRewardResult?, onLater: @escaping () -> Void,
         onClose: @escaping (RedRewardResult) -> Void) {
        _state = State(initialValue: initialState)
        self.snapshotElapsed = snapshotElapsed
        self.motionOverride = reducedMotion
        self.sprite = sprite
        self.onClaim = onClaim
        self.onLater = onLater
        self.onClose = onClose
    }

    var body: some View {
        ZStack(alignment: .top) {
            StarterCasePlate(kind: .reward, region: state.region)
            if let snapshotElapsed {
                balls(elapsed: snapshotElapsed)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reducedMotion)) { clock in
                    balls(elapsed: max(0, clock.date.timeIntervalSince(motionStart)))
                }
            }
            VStack(spacing: HGSS.ds(2)) {
                RedRewardRibbon(title: L10n.t("레드에게 승리한 기념 선물"))
                outlined(L10n.t("고르지 않은 지방의 포켓몬 한 마리를 데려갈 수 있어요"))
                // One fixed slot for the name, whichever ball is selected.
                nameTag.padding(.top, HGSS.ds(4))
            }
            .padding(.top, HGSS.Metrics.gap)
            if case .result(let result) = state.phase, result.tookReward { receivedPokemon }
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                bottom
            }
        }
        .frame(width: 512, height: 384)
        .clipped()
        .background(HGSS.paper)
        .gameKeyboard(priority: 250, handle: handle)
        .onChange(of: state.index) { _, _ in motionStart = Date() }
    }

    private func balls(elapsed: TimeInterval) -> some View {
        let selected = state.phase == .choosing || isConfirming ? state.index : nil
        let rise = reducedMotion ? 1 : min(1, elapsed / Self.riseDuration)
        let loops = StarterCasePlates.rewardLoops
        return ZStack(alignment: .topLeading) {
            if let selected {
                RedRewardGlow(elapsed: elapsed, rise: rise, reducedMotion: reducedMotion)
                    .position(x: loops[selected].x, y: loops[selected].y - StarterBallRow.seat - StarterBallRow.lift)
            }
            StarterBallRow(loops: loops, selected: selected, motionElapsed: 0, reducedMotion: true,
                           onBall: state.phase == .choosing ? { index, take in
                               laterFocused = false
                               state.move(to: index)
                               if take { state.ask() }
                           } : nil)
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
    }

    private var isConfirming: Bool { if case .confirming = state.phase { true } else { false } }

    private var nameTag: some View {
        Text(String(format: "No.%03d  ", state.candidate.dex) + state.candidate.name)
            .font(HGSS.font(HGSS.ds(10), bold: true)).foregroundStyle(HGSS.ink).lineLimit(1).fixedSize()
            .padding(.horizontal, HGSS.Metrics.gap).padding(.vertical, HGSS.ds(1))
            .background(Color.white, in: HGSSFrame(radius: HGSS.Radius.panel))
            .overlay { HGSSFrame(radius: HGSS.Radius.panel).strokeBorder(HGSS.badgeCase, lineWidth: 2) }
    }

    private var receivedPokemon: some View {
        // A soft glow rather than a hard disc, so the case stays visible around the Pokémon.
        RadialGradient(colors: [Color.white.opacity(0.9), Color.white.opacity(0)], center: .center,
                       startRadius: HGSS.ds(20), endRadius: HGSS.ds(52))
            .frame(width: HGSS.ds(104), height: HGSS.ds(104))
            .overlay {
                Group {
                    if let image = sprite(state.candidate.species) {
                        Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                    } else {
                        Text(state.candidate.name).font(HGSS.text(.secondary)).foregroundStyle(HGSS.ink)
                    }
                }
                .frame(width: HGSS.ds(80), height: HGSS.ds(80))
            }
            .offset(y: HGSS.ds(44))
            .accessibilityLabel(state.candidate.name)
    }

    @ViewBuilder private var bottom: some View {
        switch state.phase {
        case .choosing:
            HGSSPromptBar(text: L10n.t("← → 고르기 · Enter 받기"), backSelected: laterFocused, keycaps: true,
                          backTitle: L10n.t("나중에 받기"), onBack: onLater)
                .padding(HGSS.Metrics.inset)
        case .confirming(let answer):
            VStack(alignment: .trailing, spacing: 0) {
                HGSSFieldChoices(titles: [L10n.t("예"), L10n.t("아니요")], selected: answer,
                                 onHover: { state.moveAnswer(to: $0) }, onSelect: answerQuestion)
                messageWindow(L10n.t("{pokemon|을/를} 데려갈까요?", ["pokemon": state.candidate.name]))
            }
        case .result(let result):
            Button { onClose(result) } label: { messageWindow(result.message) }
                .buttonStyle(.plain)
        }
    }

    private func messageWindow(_ text: String) -> some View {
        HGSSDialogueText(text: text, lines: 2)
            .padding(.horizontal, HGSS.Metrics.dialogueInset)
            .frame(width: 512, height: HGSS.ds(48), alignment: .leading)
            .background(Color.white, in: HGSSFrame(radius: HGSS.Radius.panel))
            .overlay { HGSSFrame(radius: HGSS.Radius.panel).strokeBorder(HGSS.ink, lineWidth: 2) }
    }

    private func outlined(_ text: String) -> some View {
        Text(text).font(HGSS.text(.secondary)).foregroundStyle(.white).lineLimit(1).fixedSize()
            .shadow(color: HGSS.badgeCase, radius: 0, x: 2, y: 0).shadow(color: HGSS.badgeCase, radius: 0, x: -2, y: 0)
            .shadow(color: HGSS.badgeCase, radius: 0, x: 0, y: 2).shadow(color: HGSS.badgeCase, radius: 0, x: 0, y: -2)
    }

    private func answerQuestion(_ answer: Int) {
        guard answer == 0 else { state.cancelQuestion(); return }
        guard let result = onClaim(state.candidate.species) else { return }
        state.show(result)
    }

    /// Esc, the mouse 나중에 받기 and the menu key while choosing: the reward waits for the next panel opening.
    private func handle(_ key: GameKey) -> Bool {
        switch state.phase {
        case .choosing:
            switch key {
            case .left: laterFocused = false; state.move(to: state.index - 1)
            case .right: laterFocused = false; state.move(to: state.index + 1)
            case .number(let value): if (1...3).contains(value) { laterFocused = false; state.move(to: value - 1) }
            case .down: laterFocused = true
            case .up: laterFocused = false
            case .confirm: if laterFocused { onLater() } else { state.ask() }
            case .cancel, .back, .menu: onLater()
            default: return false
            }
        case .confirming(let answer):
            switch key {
            case .up, .down: state.moveAnswer(to: 1 - answer)
            case .confirm: answerQuestion(answer)
            case .cancel, .back, .menu: state.cancelQuestion()
            default: return false
            }
        case .result(let result):
            guard [.confirm, .cancel, .back, .menu].contains(key) else { return false }
            onClose(result)
        }
        return true
    }
}

/// The red gift ribbon with swallow-tail ends (concept 5), drawn by the app; its title is live text.
struct RedRewardRibbon: View {
    let title: String

    var body: some View {
        Text(title).font(HGSS.text(.body)).foregroundStyle(Color(red: 1, green: 0.93, blue: 0.66)).lineLimit(1).fixedSize()
            .padding(.horizontal, HGSS.ds(14)).padding(.vertical, HGSS.ds(3))
            .background {
                GeometryReader { box in
                    let w = box.size.width, h = box.size.height, tail = HGSS.ds(10)
                    ZStack {
                        Path { p in // swallow tails behind the band
                            p.addLines([CGPoint(x: -tail, y: h * 0.25), CGPoint(x: tail, y: h * 0.25), CGPoint(x: tail, y: h + 6),
                                        CGPoint(x: -tail, y: h + 6), CGPoint(x: 0, y: h * 0.6 + 3)])
                            p.closeSubpath()
                            p.addLines([CGPoint(x: w + tail, y: h * 0.25), CGPoint(x: w - tail, y: h * 0.25), CGPoint(x: w - tail, y: h + 6),
                                        CGPoint(x: w + tail, y: h + 6), CGPoint(x: w, y: h * 0.6 + 3)])
                            p.closeSubpath()
                        }
                        .fill(HGSS.StarterCase.ribbonShade)
                        HGSSFrame(radius: HGSS.Radius.panel).fill(HGSS.StarterCase.ribbon)
                        HGSSFrame(radius: HGSS.Radius.panel).strokeBorder(HGSS.ballGold, lineWidth: 2)
                    }
                }
            }
            .accessibilityAddTraits(.isHeader)
    }
}

/// Gold rays behind the rising reward ball and paper confetti that falls once over the rise.
struct RedRewardGlow: View {
    let elapsed: TimeInterval
    let rise: Double
    let reducedMotion: Bool

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            for ray in 0..<8 {
                let angle = Double(ray) * .pi / 4 + (reducedMotion ? 0 : elapsed * 0.4)
                var path = Path()
                path.move(to: center)
                path.addLine(to: CGPoint(x: center.x + cos(angle - 0.12) * 60, y: center.y + sin(angle - 0.12) * 60))
                path.addLine(to: CGPoint(x: center.x + cos(angle + 0.12) * 60, y: center.y + sin(angle + 0.12) * 60))
                path.closeSubpath()
                context.fill(path, with: .color(HGSS.StarterCase.caseRing.opacity(0.45 * rise)))
            }
            guard !reducedMotion, elapsed < RedRewardView.riseDuration else { return }
            let colors: [Color] = [HGSS.coral, HGSS.aqua, HGSS.ballGold, HGSS.selectedGreen, .white]
            let fall = elapsed / RedRewardView.riseDuration
            for piece in 0..<14 {
                let x = Double((piece * 37) % 120) - 60
                let y = -50 + fall * 100 + Double((piece * 23) % 30)
                context.fill(Path(CGRect(x: center.x + x, y: center.y + y, width: 4, height: 4)),
                             with: .color(colors[piece % colors.count].opacity(1 - fall)))
            }
        }
        .frame(width: 128, height: 128)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
