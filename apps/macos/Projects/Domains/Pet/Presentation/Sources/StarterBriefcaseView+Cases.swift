import PetDomain
import SwiftUI

/// The two-case starter screen (Johto on): choose a case, it opens, pick one of its three balls, then the existing
/// confirmation and reveal (spec 2026-12-18-starter-briefcase-redesign).
extension StarterBriefcaseView {
    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    @ViewBuilder var caseFlow: some View {
        Group {
            switch selection.phase {
            case .preview, .submitting:
                VStack(spacing: 0) {
                    StarterSceneReveal(reducedMotion: reducedMotion, snapshotElapsed: snapshotElapsed) { preview }
                    dialogue(at: snapshotElapsed.map { selection.previewedAt + $0 }
                        ?? (confirmationReady ? now : selection.previewedAt))
                }
            default:
                ZStack(alignment: .topLeading) {
                    if let snapshotElapsed {
                        caseScene(transition: snapshotElapsed, motion: snapshotElapsed)
                    } else {
                        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reducedMotion && !isTransitioning)) { clock in
                            caseScene(transition: now - selection.transitionStartedAt,
                                      motion: max(0, clock.date.timeIntervalSince(motionStart)))
                        }
                    }
                    caseOverlay
                }
            }
        }
        .frame(width: 512, height: 384)
        .background(HGSS.paper)
        .gameKeyboard(priority: 250, handle: handleKey)
        .onChange(of: selection.index) { _, _ in motionStart = Date(); onCandidateChange(selection) }
        .onChange(of: selection.regionIndex) { _, _ in motionStart = Date(); onCandidateChange(selection) }
        .task(id: "\(selection.phase)-\(selection.transitionStartedAt)") {
            guard isTransitioning, snapshotElapsed == nil else { return }
            let duration = StarterCaseOpening.duration(reducedMotion: reducedMotion)
            let remaining = max(0, duration - (now - selection.transitionStartedAt))
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            guard !Task.isCancelled else { return }
            selection.skipTransition() // the task id pins this transition; uptime may jump over a system sleep
        }
        .task(id: selection.previewedAt) {
            confirmationReady = false
            guard selection.phase == .preview, snapshotElapsed == nil else { return }
            let remaining = max(0, 0.5 - (now - selection.previewedAt))
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            guard !Task.isCancelled else { return }
            confirmationReady = true
        }
        .onDisappear { selection.reopen(); failure = nil; confirmationReady = false; backFocused = false }
    }

    private var isTransitioning: Bool { selection.phase == .opening || selection.phase == .closing }

    private func caseScene(transition: TimeInterval, motion: TimeInterval) -> some View {
        StarterCaseScene(state: selection, transitionElapsed: transition, motionElapsed: motion, reducedMotion: reducedMotion,
            onCase: { index, open in
                selection.moveCase(to: index)
                if open { selection.openCase(at: now) }
            },
            onBall: { index, open in
                backFocused = false
                selection.move(to: index)
                if open { selection.preview(at: now) }
            })
    }

    @ViewBuilder private var caseOverlay: some View {
        switch selection.phase {
        case .choosingCase:
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                caseQuestion
            }
        case .choosing:
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    StarterRegionLabel(regions: selection.regions, current: selection.region)
                    Spacer(minLength: 0)
                    StarterDexCard(candidate: selection.candidate)
                }
                .padding(HGSS.Metrics.gap)
                Spacer(minLength: 0)
                HGSSPromptBar(text: L10n.t("← → 고르기 · Enter 볼 열기"), backSelected: backFocused, keycaps: true, onBack: closeCase)
                    .padding(HGSS.Metrics.inset)
            }
        default:
            EmptyView()
        }
    }

    /// Bottom window of the case choice, edge to edge like the Kanto case's question window.
    private var caseQuestion: some View {
        VStack(alignment: .leading, spacing: HGSS.Metrics.gap) {
            HGSSDialogueText(text: L10n.t("어느 가방을 열까요?"), lines: 1)
            HGSSKeyHint(text: L10n.t("← → 가방 고르기 · Enter 열기")).font(HGSS.text(.secondary))
        }
        .foregroundStyle(HGSS.ink)
        .padding(.horizontal, 20)
        .frame(width: 504, height: 92, alignment: .leading)
        .background(Color(red: 0.98, green: 0.99, blue: 0.98), in: HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0).strokeBorder(HGSS.ink, lineWidth: 2) }
        .padding(4)
        .background(HGSS.slate)
    }

    /// Esc, the mouse 돌아가기 and the menu key inside the case all come here.
    func closeCase() {
        backFocused = false
        selection.closeCase(at: now)
    }

    /// Keys of the case screens; nil leaves the key to the preview handling shared with the Kanto case.
    func handleCaseKey(_ key: GameKey) -> Bool? {
        switch selection.phase {
        case .choosingCase:
            switch key {
            case .left: selection.moveCase(to: selection.regionIndex - 1)
            case .right: selection.moveCase(to: selection.regionIndex + 1)
            case .number(let value): if selection.regions.indices.contains(value - 1) { selection.moveCase(to: value - 1) }
            case .confirm: selection.openCase(at: now)
            case .up, .down: break
            default: return false
            }
            return true
        case .opening, .closing:
            // Input waits for the scene; Enter jumps to its last frame.
            if key == .confirm { selection.skipTransition() }
            return true
        case .choosing:
            switch key {
            case .left: backFocused = false; selection.move(to: selection.index - 1)
            case .right: backFocused = false; selection.move(to: selection.index + 1)
            case .number(let value): if (1...3).contains(value) { backFocused = false; selection.move(to: value - 1) }
            case .down: backFocused = true
            case .up: backFocused = false
            case .confirm: if backFocused { closeCase() } else { selection.preview(at: now) }
            case .cancel, .back, .menu: closeCase()
            default: return false
            }
            return true
        case .preview, .submitting:
            return nil
        }
    }
}
