import PetDomain
import AppKit
import SwiftUI

@MainActor
struct StarterBriefcaseView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReducedMotion
    @State var selection: StarterSelectionState
    @State var motionStart = Date()
    @State var failure: String?
    @State var confirmationReady = false
    /// Inside the case, ↓ moves the cursor to 돌아가기 (the mouse's way back).
    @State var backFocused = false
    let onCandidateChange: (StarterSelectionState) -> Void
    let sprite: @MainActor (String) -> NSImage?
    let onChoose: (String) -> Bool
    let snapshotElapsed: TimeInterval?
    let motionOverride: Bool?
    var reducedMotion: Bool { motionOverride ?? systemReducedMotion }

    init(initialState: StarterSelectionState = .init(), snapshotElapsed: TimeInterval? = nil, reducedMotion: Bool? = nil,
         onCandidateChange: @escaping (StarterSelectionState) -> Void = { _ in },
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
        if selection.hasCases {
            caseFlow
        } else {
            kantoCase
        }
    }

    /// The three-Kanto case (Johto off), unchanged.
    private var kantoCase: some View {
        VStack(spacing: 0) {
            StarterSceneReveal(reducedMotion: reducedMotion, snapshotElapsed: snapshotElapsed) {
                if selection.phase == .choosing {
                    ZStack(alignment: .topLeading) {
                        if let snapshotElapsed {
                            artwork(elapsed: snapshotElapsed)
                        } else if reducedMotion {
                            artwork(elapsed: 0)
                        } else {
                            TimelineView(.animation(minimumInterval: 1.0 / 30)) { clock in
                                artwork(elapsed: max(0, clock.date.timeIntervalSince(motionStart)))
                            }
                        }
                        ForEach(0..<3, id: \.self) { index in
                            let candidate = StarterSelectionState.candidates[index]
                            Button {
                                selection.move(to: index)
                                selection.preview(at: ProcessInfo.processInfo.systemUptime)
                            } label: {
                                Color.clear.frame(width: 80, height: 76).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { entered in
                                if entered { selection.move(to: index) }
                            }
                            .position(x: StarterBriefcaseArtwork.ballCenters[index].x * 2,
                                      y: StarterBriefcaseArtwork.ballCenters[index].y * 2)
                            .accessibilityLabel(L10n.t("{candidate}의 몬스터볼", ["candidate": candidate.name]))
                            .accessibilityValue(selection.index == index ? L10n.t("선택됨") : "")
                            .accessibilityHint(L10n.t("포켓몬을 확인합니다. 아직 확정되지 않습니다."))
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
        .onChange(of: selection.index) { _, _ in
            motionStart = Date()
            onCandidateChange(selection)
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

    func artwork(elapsed: TimeInterval) -> some View {
        StarterBriefcaseArtwork(selected: selection.index, elapsed: elapsed, reducedMotion: reducedMotion)
    }

    var preview: some View {
        ZStack {
            if selection.hasCases {
                StarterCasePlate(kind: .open, region: selection.region)
                    .frame(width: 512, height: 264, alignment: .bottom)
            } else {
                StarterBriefcaseArtwork(selected: -1, elapsed: 0, reducedMotion: true)
                    .scaleEffect(1.18, anchor: .bottom)
            }
            Circle()
                .fill(Color.white)
                .frame(width: 216, height: 216)
                .overlay {
                    Group {
                        if let image = sprite(selection.candidate.species) {
                            Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                        } else {
                            VStack(spacing: 12) {
                                HGSSResourceSprite(name: "item-poke-ball", size: HGSS.Metrics.itemIcon)
                                Text(selection.candidate.name).font(HGSS.text(.secondary))
                            }
                        }
                    }
                    .frame(width: 176, height: 176)
                    .accessibilityLabel(selection.candidate.name)
                }
                .offset(y: 14)
        }
        .frame(width: 512, height: 264)
        .clipped()
    }

    func dialogue(at time: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: selection.phase == .choosing ? 8 : 3) {
            if selection.phase != .choosing {
                Text("\(selection.candidate.classification)  \(selection.candidate.name)")
                    .hgssDialogue(ink: Color(red: 0.78, green: 0.22, blue: 0.16), compact: true)
                    .lineLimit(1)
            }
            HGSSDialogueText(text: failure ?? (selection.phase == .choosing ? L10n.t("어느 포켓몬과 함께할까요?") : L10n.t("이 포켓몬으로 하겠습니까?")), lines: 1)
            if selection.phase == .choosing {
                HStack {
                    Text(L10n.t("← → 선택   Enter 확인")).font(HGSS.text(.secondary))
                    Spacer()
                    Text("\(selection.index + 1) / 3").font(HGSS.text(.secondary))
                }
            } else {
                HStack(spacing: 12) {
                    Button(selection.canConfirm(at: time) ? L10n.t("함께하기") : L10n.t("잠시만요")) { selection.moveConfirmation(to: 0); confirm() }
                        .buttonStyle(HGSSButtonStyle(selected: selection.confirmationIndex == 0))
                        .accessibilityValue(selection.confirmationIndex == 0 ? L10n.t("선택됨") : "")
                        .disabled(!selection.canConfirm(at: time))
                    Button(L10n.t("다시 고르기")) { selection.back(); failure = nil }
                        .buttonStyle(HGSSButtonStyle(selected: selection.confirmationIndex == 1))
                        .accessibilityValue(selection.confirmationIndex == 1 ? L10n.t("선택됨") : "")
                        .disabled(selection.phase == .submitting)
                    Spacer(minLength: 0)
                    Text(L10n.t("Esc/B 취소")).font(HGSS.font(12))
                }
                .font(HGSS.font(16))
            }
        }
        .foregroundStyle(HGSS.ink)
        .padding(.horizontal, 20)
        .frame(width: 504, height: selection.phase == .choosing ? 92 : 112, alignment: .leading)
        .background(Color(red: 0.98, green: 0.99, blue: 0.98), in: HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0).strokeBorder(HGSS.ink, lineWidth: 2) }
        .padding(4)
        .background(HGSS.slate)
    }

    func confirm() {
        guard let species = selection.confirm(at: ProcessInfo.processInfo.systemUptime) else { return }
        if !onChoose(species) {
            selection.rejected()
            failure = L10n.t("지금은 선택할 수 없어요. 다시 시도해 주세요.")
        }
    }

    func handleKey(_ key: GameKey) -> Bool {
        if selection.phase == .submitting { return key == .confirm }
        if selection.hasCases, let handled = handleCaseKey(key) { return handled }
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
