import AppKit
import SwiftUI
import Testing
@testable import PetPresentation

struct HGSSGameShellMetricsTests {
    @MainActor @Test func menuReturnsToItsPositionAfterBattlePanelIsPushedUp() async throws {
        let app = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let visible = screen.visibleFrame
        let defaults = UserDefaults.standard
        let keys = [PetDisplayPreferences.panelTopLeftKey, PetDisplayPreferences.panelZoomKey]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
        }
        // A zoom the screen's limits allow; a large display raises the minimum above 1.
        let zoom = PetDisplayPreferences.clampedZoom(1.03, baseScale: 0.625,
            unscaled: HGSSGameShellMetrics(dualScreen: false, displayScale: 1).unscaledSize, visibleFrame: visible)
        let menuHeight = HGSSGameShellMetrics(dualScreen: false, displayScale: 0.625 * zoom).size.height
        let menuBottom = visible.minY + 16
        let topLeft = [Double(visible.midX - 100), Double(menuBottom + menuHeight)]
        defaults.set(topLeft, forKey: PetDisplayPreferences.panelTopLeftKey)
        defaults.set(zoom, forKey: PetDisplayPreferences.panelZoomKey)

        let knownWindows = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: panelFixture(dualScreen: false))
        let window = NSWindow(contentRect: CGRect(x: visible.midX, y: visible.midY, width: 64, height: 64),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }

        func waitUntil(_ condition: () -> Bool) async throws -> Bool {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(2))
            while !condition(), clock.now < deadline {
                host.layoutSubtreeIfNeeded()
                try await clock.sleep(for: .milliseconds(20))
            }
            return condition()
        }
        func newPanel() -> NSWindow? {
            app.windows.first { $0 is NSPanel && $0.isVisible && !knownWindows.contains($0.windowNumber) }
        }
        let opened = try await waitUntil { newPanel() != nil }
        try #require(opened)
        let panel = try #require(newPanel())
        let before = panel.frame
        #expect(abs(before.minY - menuBottom) <= 1)
        host.rootView = panelFixture(dualScreen: true)
        let expanded = try await waitUntil { panel.frame.height > before.height }
        try #require(expanded)
        #expect(abs(panel.frame.minY - visible.minY) <= 1)
        #expect(panel.frame.maxY > before.maxY)

        // Reproduce a deferred AppKit move for the rounded frame after the presenter applies its layout.
        panel.setFrameOrigin(CGPoint(x: panel.frame.minX, y: panel.frame.minY + 1))
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: panel)
        #expect(defaults.array(forKey: PetDisplayPreferences.panelTopLeftKey) as? [Double] == topLeft)
        host.rootView = panelFixture(dualScreen: false)
        let shrank = try await waitUntil { abs(panel.frame.height - before.height) <= 1 }
        try #require(shrank)
        #expect(abs(panel.frame.minX - before.minX) <= 1)
        #expect(abs(panel.frame.minY - before.minY) <= 1)
        #expect(defaults.array(forKey: PetDisplayPreferences.panelTopLeftKey) as? [Double] == topLeft)
        #expect(PetDisplayPreferences.panelZoom() == zoom)
    }

    /// Spec 2026-12-14-browser-like-panel-resize: a wider window keeps its width with margins, ⌘+ and ⌘0 zoom the
    /// game screen and fit the window to it again.
    @MainActor @Test func panelResizesLikeABrowserWindow() async throws {
        let app = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let visible = screen.visibleFrame
        let defaults = UserDefaults.standard
        let keys = [PetDisplayPreferences.panelTopLeftKey, PetDisplayPreferences.panelZoomKey]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        let unscaled = HGSSGameShellMetrics(dualScreen: false, displayScale: 1).unscaledSize
        let limits = PetDisplayPreferences.zoomLimits(baseScale: 0.625, unscaled: unscaled, visibleFrame: visible)
        defaults.set([Double(visible.minX + 20), Double(visible.maxY - 20)], forKey: PetDisplayPreferences.panelTopLeftKey)
        defaults.set(Double(limits.lowerBound), forKey: PetDisplayPreferences.panelZoomKey)

        let knownWindows = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: panelFixture(dualScreen: false))
        let window = NSWindow(contentRect: CGRect(x: visible.midX, y: visible.midY, width: 64, height: 64),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func waitUntil(_ condition: () -> Bool) async throws -> Bool {
            let clock = ContinuousClock(), deadline = clock.now.advanced(by: .seconds(2))
            while !condition(), clock.now < deadline {
                host.layoutSubtreeIfNeeded()
                try await clock.sleep(for: .milliseconds(20))
            }
            return condition()
        }
        let opened = try await waitUntil { app.windows.contains { $0 is NSPanel && $0.isVisible && !knownWindows.contains($0.windowNumber) } }
        try #require(opened)
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !knownWindows.contains($0.windowNumber) })
        let snug = panel.frame

        // Dragging the right edge out: the window keeps the new width, the game screen keeps its height-limited zoom.
        panel.setFrame(CGRect(x: snug.minX, y: snug.minY, width: snug.width + 200, height: snug.height), display: true)
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: panel)
        try await Task.sleep(for: .milliseconds(200))
        #expect(abs(panel.frame.width - (snug.width + 200)) <= 1 && abs(panel.frame.height - snug.height) <= 1)
        #expect(abs(PetDisplayPreferences.panelZoom() - limits.lowerBound) < 0.001)

        // ⌘+ zooms one step and fits the window to the game screen again.
        let plus = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, characters: "=", charactersIgnoringModifiers: "=", isARepeat: false, keyCode: 24))
        app.postEvent(plus, atStart: false)
        // Dequeuing runs the app's local key monitors, as the running app's event loop does.
        if let event = app.nextEvent(matching: .keyDown, until: Date(timeIntervalSinceNow: 0.2), inMode: .default, dequeue: true) {
            app.sendEvent(event)
        }
        let zoomed = try await waitUntil { PetDisplayPreferences.panelZoom() > limits.lowerBound + 0.001 }
        try #require(zoomed)
        let stepped = PetDisplayPreferences.steppedZoom(limits.lowerBound, by: .step(1), limits: limits)
        #expect(abs(PetDisplayPreferences.panelZoom() - stepped) < 0.001)
        let fitted = try await waitUntil { abs(panel.frame.width - unscaled.width * 0.625 * stepped) <= 1 }
        #expect(fitted)
        #expect(abs(panel.frame.height - unscaled.height * 0.625 * stepped) <= 1)
    }

    private func panelFixture(dualScreen: Bool) -> some View {
        Color.clear.frame(width: 64, height: 64)
            .pixelGamePanel(isPresented: .constant(true), dualScreen: dualScreen) { Color.clear }
    }

    @Test func normalAndBattleCanvasIncludeTheSameChromeGutters() {
        for dualScreen in [false, true] {
            let metrics = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: 0.5)
            let bounds = CGRect(origin: .zero, size: metrics.unscaledSize)
            #expect(bounds.contains(metrics.contentRect))
            #expect(metrics.contentRect.minX == 8 && metrics.contentRect.minY == 36)
            #expect(bounds.maxX - metrics.contentRect.maxX == 12)
            #expect(bounds.maxY - metrics.contentRect.maxY == 12)
            #expect(metrics.canvas == CGSize(width: 512, height: dualScreen ? 768 : 384))
        }
    }

    @Test func renderedShellDimensionsAlwaysUseTheActualScale() {
        let normal = HGSSGameShellMetrics(dualScreen: false)
        #expect(normal.size == CGSize(width: 332.5, height: 270))
        #expect(HGSSGameShellMetrics(dualScreen: false, displayScale: 1).size == CGSize(width: 532, height: 432))
        for scale in [CGFloat(0.5), 1] {
            #expect(HGSSGameShellMetrics(dualScreen: true, displayScale: scale).size == HGSSBattlePanelMetrics.size(scale: scale))
        }
    }

    @MainActor @Test func hostingIdealTracksNormalBattleNormalTransitions() {
        func shell(dualScreen: Bool) -> AnyView {
            AnyView(HGSSGameShell(onClose: {}, dualScreen: dualScreen, displayScale: dualScreen ? 0.5 : 0.625) {
                Color.clear.frame(width: 512, height: dualScreen ? 768 : 384)
            })
        }
        let host = NSHostingView(rootView: shell(dualScreen: false))
        for dualScreen in [false, true, false] {
            host.rootView = shell(dualScreen: dualScreen)
            let metrics = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: dualScreen ? 0.5 : 0.625)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width == ceil(metrics.size.width))
            #expect(host.fittingSize.height == ceil(metrics.size.height))
        }
    }
}
