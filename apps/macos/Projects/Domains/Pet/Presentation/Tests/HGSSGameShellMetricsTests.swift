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
        // The panel then snaps to whole screen pixels per DS pixel (spec 2026-12-19-pixel-perfect-panel-scale).
        let unscaled = HGSSGameShellMetrics(dualScreen: false, displayScale: 1).unscaledSize
        let zoom = PetDisplayPreferences.pixelZoom(1.03, baseScale: 0.625, backing: screen.backingScaleFactor,
            limits: PetDisplayPreferences.zoomLimits(baseScale: 0.625, unscaled: unscaled, visibleFrame: visible))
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

    /// Spec 2026-12-14-browser-like-panel-resize: ⌘+ zooms the open panel one step and ⌘0 returns it to the default,
    /// both from the same top-left corner.
    @MainActor @Test func commandPlusAndZeroZoomTheOpenPanel() async throws {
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
        let start = panel.frame
        func press(_ character: String, keyCode: UInt16) throws {
            let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: character, charactersIgnoringModifiers: character,
                isARepeat: false, keyCode: keyCode))
            app.postEvent(key, atStart: false)
            // Dequeuing runs the app's local key monitors, as the running app's event loop does.
            if let event = app.nextEvent(matching: .keyDown, until: Date(timeIntervalSinceNow: 0.2), inMode: .default, dequeue: true) {
                app.sendEvent(event)
            }
        }

        try press("=", keyCode: 24)
        // The panel opens on the whole-pixel step nearest the saved zoom (spec 2026-12-19-pixel-perfect-panel-scale).
        let backing = panel.backingScaleFactor
        let opening = PetDisplayPreferences.pixelZoom(limits.lowerBound, baseScale: 0.625, backing: backing, limits: limits)
        let stepped = PetDisplayPreferences.steppedZoom(opening, by: .step(1), baseScale: 0.625, backing: backing, limits: limits)
        let zoomed = try await waitUntil { abs(panel.frame.width - unscaled.width * 0.625 * stepped) <= 1 }
        try #require(zoomed)
        #expect(abs(PetDisplayPreferences.panelZoom() - stepped) < 0.001)
        #expect(abs(panel.frame.height - unscaled.height * 0.625 * stepped) <= 1)
        #expect(abs(panel.frame.minX - start.minX) <= 1 && abs(panel.frame.maxY - start.maxY) <= 1)

        try press("0", keyCode: 29)
        let reset = PetDisplayPreferences.steppedZoom(stepped, by: .reset, baseScale: 0.625, backing: backing, limits: limits)
        let restored = try await waitUntil { abs(panel.frame.width - unscaled.width * 0.625 * reset) <= 1 }
        #expect(restored)
        #expect(abs(PetDisplayPreferences.panelZoom() - reset) < 0.001)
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
