import SwiftUI

/// Authored stepped reveal; does not reproduce Nintendo's 3D lid animation.
struct StarterSceneReveal<Content: View>: View {
    let reducedMotion: Bool
    let snapshotElapsed: TimeInterval?
    @ViewBuilder let content: () -> Content
    @State private var started = Date()
    @State private var completed = false

    nonisolated static func visibleHeight(elapsed: TimeInterval, reducedMotion: Bool) -> CGFloat {
        guard !reducedMotion else { return 284 }
        guard elapsed.isFinite else { return 284 }
        let step = min(4, max(0, Int(max(0, min(elapsed, 0.3)) / 0.075)))
        return CGFloat(step) * 71
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.075, paused: completed || reducedMotion || snapshotElapsed != nil)) { clock in
            let elapsed = snapshotElapsed ?? (completed ? 0.3 : max(0, clock.date.timeIntervalSince(started)))
            content()
                .mask(alignment: .bottom) {
                    Rectangle().frame(height: Self.visibleHeight(elapsed: elapsed, reducedMotion: reducedMotion))
                }
                .background(HGSS.paper)
        }
        .task {
            started = Date()
            completed = false
            guard !reducedMotion, snapshotElapsed == nil else { return }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !Task.isCancelled else { return }
            completed = true
        }
    }
}
