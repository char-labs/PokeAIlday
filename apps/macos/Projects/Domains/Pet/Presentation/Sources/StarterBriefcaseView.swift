import AppKit
import SwiftUI

@MainActor
struct StarterBriefcaseView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReducedMotion
    @State private var selection: StarterSelectionState
    @State private var motionStart = Date()
    @State private var failure: String?
    @State private var confirmationReady = false
    let onCandidateChange: (Int) -> Void
    let sprite: @MainActor (String) -> NSImage?
    let onChoose: (String) -> Bool
    let snapshotElapsed: TimeInterval?
    let motionOverride: Bool?
    private var reducedMotion: Bool { motionOverride ?? systemReducedMotion }

    init(initialState: StarterSelectionState = .init(), snapshotElapsed: TimeInterval? = nil, reducedMotion: Bool? = nil,
         onCandidateChange: @escaping (Int) -> Void = { _ in },
         sprite: @escaping @MainActor (String) -> NSImage? = { HGSSBattleSpriteStore.image(name: $0, back: false) },
         onChoose: @escaping (String) -> Bool) {
        _selection = State(initialValue: initialState)
        self.onCandidateChange = onCandidateChange
        self.snapshotElapsed = snapshotElapsed
        self.motionOverride = reducedMotion
        self.sprite = sprite
        self.onChoose = onChoose
    }

    var body: some View {
        VStack(spacing: 0) {
            StarterSceneReveal(reducedMotion: reducedMotion, snapshotElapsed: snapshotElapsed) {
                if selection.phase == .choosing {
                    ZStack(alignment: .topLeading) {
                        if let snapshotElapsed {
                            artwork(elapsed: snapshotElapsed)
                        } else if reducedMotion {
                            artwork(elapsed: 0)
                        } else {
                            TimelineView(.animation(minimumInterval: 0.1)) { clock in
                                artwork(elapsed: max(0, clock.date.timeIntervalSince(motionStart)))
                            }
                        }
                        ForEach(0..<3, id: \.self) { index in
                            let candidate = StarterSelectionState.candidates[index]
                            Button {
                                selection.move(to: index)
                                selection.preview(at: ProcessInfo.processInfo.systemUptime)
                            } label: {
                                Color.clear.frame(width: 104, height: 112).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { entered in
                                if entered { selection.move(to: index) }
                            }
                            .position(x: CGFloat(70 + index * 58) * 2, y: 168)
                            .accessibilityLabel("\(candidate.name)의 몬스터볼")
                            .accessibilityValue(selection.index == index ? "선택됨" : "")
                            .accessibilityHint("포켓몬을 확인합니다. 아직 확정되지 않습니다.")
                        }
                    }
                    .frame(width: 512, height: 284)
                } else {
                    preview
                }
            }
            .id(selection.phase == .choosing)
            if selection.phase == .choosing {
                dialogue(at: 0)
            } else {
                dialogue(at: snapshotElapsed.map { selection.previewedAt + $0 }
                    ?? (confirmationReady ? ProcessInfo.processInfo.systemUptime : selection.previewedAt))
            }
        }
        .frame(width: 512, height: 384)
        .background(HGSS.paper)
        .gameKeyboard(priority: 250, handle: handleKey)
        .onChange(of: selection.index) { _, index in
            motionStart = Date()
            onCandidateChange(index)
        }
        .task(id: selection.previewedAt) {
            confirmationReady = false
            guard selection.phase == .preview, snapshotElapsed == nil else { return }
            let remaining = max(0, 0.5 - (ProcessInfo.processInfo.systemUptime - selection.previewedAt))
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            guard !Task.isCancelled else { return }
            confirmationReady = true
        }
        .onDisappear { selection.reopen(); failure = nil; confirmationReady = false }
    }

    private func artwork(elapsed: TimeInterval) -> some View {
        StarterBriefcaseArtwork(selected: selection.index, elapsed: elapsed, reducedMotion: reducedMotion)
    }

    private var preview: some View {
        HStack(spacing: 12) {
            Group {
                if let image = sprite(selection.candidate.species) {
                    Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                } else {
                    // A named fallback, never the anonymous question-mark circle.
                    VStack(spacing: 12) {
                        HGSSResourceSprite(name: "item-poke-ball", size: 48)
                        Text(selection.candidate.name).font(HGSS.text())
                    }
                }
            }
            .frame(width: 192, height: 192)
            .accessibilityLabel(selection.candidate.name)
            VStack(alignment: .leading, spacing: 18) {
                Text(selection.candidate.name).font(HGSS.text())
                Text(selection.candidate.type).font(HGSS.text(.secondary)).foregroundStyle(HGSS.darkGreen)
                Text("작은 만남이\n모험의 시작이 돼요.")
                    .font(HGSS.text(.secondary)).lineSpacing(6)
            }
            .frame(width: 232, alignment: .leading)
        }
        .frame(width: 512, height: 284)
        .foregroundStyle(HGSS.ink)
        .background(Color(red: 0.91, green: 0.93, blue: 0.82))
        .overlay(alignment: .top) { Rectangle().fill(HGSS.slate).frame(height: 4) }
    }

    private func dialogue(at time: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(failure ?? (selection.phase == .choosing ? "어느 포켓몬과 함께할까요?" : "이 포켓몬과 함께할까요?"))
                .font(HGSS.text()).lineLimit(1).minimumScaleFactor(0.8)
            if selection.phase == .choosing {
                HStack {
                    Text("← → 선택   Enter 확인").font(HGSS.text(.secondary))
                    Spacer()
                    Text("\(selection.index + 1) / 3").font(HGSS.text(.secondary))
                }
            } else {
                HStack(spacing: 12) {
                    Button(selection.canConfirm(at: time) ? "함께하기" : "잠시만요") { selection.moveConfirmation(to: 0); confirm() }
                        .buttonStyle(HGSSButtonStyle(selected: selection.confirmationIndex == 0))
                        .accessibilityValue(selection.confirmationIndex == 0 ? "선택됨" : "")
                        .disabled(!selection.canConfirm(at: time))
                    Button("다시 고르기") { selection.back(); failure = nil }
                        .buttonStyle(HGSSButtonStyle(selected: selection.confirmationIndex == 1))
                        .accessibilityValue(selection.confirmationIndex == 1 ? "선택됨" : "")
                        .disabled(selection.phase == .submitting)
                    Spacer(minLength: 0)
                    Text("Esc/B 취소").font(HGSS.font(12))
                }
                .font(HGSS.text(.secondary))
            }
        }
        .foregroundStyle(HGSS.ink)
        .padding(.horizontal, 20)
        .frame(width: 504, height: 92, alignment: .leading)
        .background(Color(red: 1, green: 0.99, blue: 0.91), in: HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0).strokeBorder(HGSS.ink, lineWidth: 2) }
        .padding(4)
        .background(HGSS.slate)
    }

    private func confirm() {
        guard let species = selection.confirm(at: ProcessInfo.processInfo.systemUptime) else { return }
        if !onChoose(species) {
            selection.rejected()
            failure = "지금은 선택할 수 없어요. 다시 시도해 주세요."
        }
    }

    private func handleKey(_ key: GameKey) -> Bool {
        if selection.phase == .submitting { return key == .confirm }
        if key == .confirm {
            if selection.phase == .choosing { selection.preview(at: ProcessInfo.processInfo.systemUptime) }
            else if selection.confirmationIndex == 1 { selection.back(); failure = nil }
            else { confirm() }
            return true
        }
        if key == .cancel || key == .back, selection.phase == .preview {
            selection.back(); failure = nil
            return true
        }
        if selection.phase == .preview {
            if key == .left { selection.moveConfirmation(to: 0); return true }
            if key == .right { selection.moveConfirmation(to: 1); return true }
        }
        if selection.phase == .choosing {
            switch key {
            case .left: selection.move(to: selection.index - 1)
            case .right: selection.move(to: selection.index + 1)
            case .number(let value): if (1...3).contains(value) { selection.move(to: value - 1) }
            case .up, .down: break
            default: return false
            }
            return true
        }
        return false
    }
}
