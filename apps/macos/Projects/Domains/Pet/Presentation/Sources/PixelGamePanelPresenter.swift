import PetDomain
import AppKit
import SwiftUI

extension View {
    func pixelGamePanel<PanelContent: View>(isPresented: Binding<Bool>, dualScreen: Bool = false,
                                           @ViewBuilder content: () -> PanelContent) -> some View {
        background(PixelGamePanelPresenter(isPresented: isPresented, dualScreen: dualScreen, content: content()))
    }
}

private struct PixelGamePanelPresenter<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let dualScreen: Bool
    let content: Content

    func makeCoordinator() -> Coordinator { Coordinator(isPresented: $isPresented) }

    func makeNSView(context: Context) -> PanelAnchorView {
        let view = PanelAnchorView()
        context.coordinator.anchor = view
        view.onWindowChange = { [weak coordinator = context.coordinator] in coordinator?.synchronize() }
        return view
    }

    func updateNSView(_ view: PanelAnchorView, context: Context) {
        let coordinator = context.coordinator
        coordinator.isPresented = $isPresented
        coordinator.dualScreen = dualScreen
        coordinator.content = AnyView(content)
        // NSViewRepresentable updates must not synchronously mutate the presentation binding.
        DispatchQueue.main.async { [weak coordinator] in coordinator?.synchronize() }
    }

    static func dismantleNSView(_ view: PanelAnchorView, coordinator: Coordinator) {
        view.onWindowChange = nil
        coordinator.dispose()
    }

    @MainActor
    final class Coordinator: NSObject {
        var isPresented: Binding<Bool>
        var content = AnyView(EmptyView())
        var dualScreen = false
        weak var anchor: PanelAnchorView?
        private var panel: PixelGamePanel?
        private var host: NSHostingView<AnyView>?
        private var localMonitor: Any?
        private var globalMonitor: Any?
        private var observers: [(NotificationCenter, NSObjectProtocol)] = []
        private var disposed = false
        private var baseScale: CGFloat = 0.625

        init(isPresented: Binding<Bool>) { self.isPresented = isPresented }

        func synchronize() {
            guard !disposed else { return }
            guard isPresented.wrappedValue, let parent = anchor?.window else {
                hide()
                return
            }
            guard let anchor else { return }
            let rect = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
            let screen = NSScreen.screens.max { a, b in
                let x = a.frame.intersection(rect), y = b.frame.intersection(rect)
                return (x.isNull ? 0 : x.width * x.height) < (y.isNull ? 0 : y.width * y.height)
            } ?? parent.screen ?? NSScreen.main
            guard let screen else { return }
            let base = dualScreen ? HGSSBattlePanelMetrics.scale(visibleSize: screen.visibleFrame.size) : 0.625
            baseScale = base
            let unscaled = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: 1).unscaledSize
            let zoom = PetDisplayPreferences.clampedZoom(PetDisplayPreferences.panelZoom(), baseScale: base,
                                                        unscaled: unscaled, visibleFrame: screen.visibleFrame)
            let scale = base * zoom
            let metrics = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: scale)
            let view = AnyView(HGSSGameShell(onClose: { [weak self] in self?.dismiss() },
                                           dualScreen: dualScreen, displayScale: scale) { content })
            if let host { host.rootView = view }
            else {
                let panel = PixelGamePanel()
                let host = NSHostingView(rootView: view)
                // The shell owns window dimensions; stale content ideals must not resize it.
                host.sizingOptions = []
                host.autoresizingMask = [.width, .height]
                panel.contentView = host
                panel.setAccessibilityLabel(L10n.t("PokeAIlday 펫 화면"))
                self.panel = panel
                self.host = host
            }
            guard let panel else { return }
            let wasVisible = panel.isVisible
            if panel.parent !== parent {
                panel.parent?.removeChildWindow(panel)
                parent.addChildWindow(panel, ordered: .above)
            }
            let frame = PetDisplayPreferences.panelTopLeft().map {
                PetDisplayPreferences.frame(topLeft: $0, size: metrics.size, visibleFrame: screen.visibleFrame)
            } ?? PixelPanelPlacement.frame(anchor: rect, size: metrics.size, visibleFrame: screen.visibleFrame)
            panel.contentAspectRatio = metrics.size
            let limits = PetDisplayPreferences.panelZoomRange
            panel.contentMinSize = NSSize(width: unscaled.width * base * limits.lowerBound, height: unscaled.height * base * limits.lowerBound)
            panel.contentMaxSize = NSSize(width: min(unscaled.width * base * limits.upperBound, screen.visibleFrame.width),
                                          height: min(unscaled.height * base * limits.upperBound, screen.visibleFrame.height))
            panel.dragRegionHeight = 36 * scale
            panel.dragRegionTrailingInset = 100 * scale
            if panel.frame != frame && !panel.inLiveResize { panel.setFrame(frame, display: false) }
            host?.setFrameSize(metrics.size)
            host?.layoutSubtreeIfNeeded()
            if !wasVisible {
                installMonitors(parent: parent)
                panel.makeKeyAndOrderFront(nil)
            }
        }

        private func installMonitors(parent: NSWindow) {
            removeMonitors()
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
                guard let self else { return event }
                if NSApp.modalWindow != nil { return event }
                if event.type == .keyDown {
                    guard event.window === self.panel || event.window === parent else { return event }
                    if let steps = PetDisplayShortcut.steps(for: event) { PetDisplayPreferences.stepPetScale(by: steps); return nil }
                    if GameKeyboardRouter.isTextInput(event.window?.firstResponder) { return event }
                    if GameKeyboardRouter.shared.route(event, in: self.panel) { return nil }
                    if event.keyCode == 53, event.window === self.panel { self.dismiss(); return nil }
                    return event
                }
                if event.window === self.panel { return event }
                // Let the pet button itself toggle. Dismissing here would reopen it on mouse-up.
                if let anchor = self.anchor, event.window === anchor.window {
                    let point = anchor.convert(event.locationInWindow, from: nil)
                    if anchor.bounds.contains(point) { return event }
                }
                if !self.dualScreen { self.dismiss() }
                return event
            }
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                guard NSApp.modalWindow == nil else { return }
                guard let self, !self.dualScreen else { return }
                self.dismiss()
            }
            let center = NotificationCenter.default
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification] {
                observe(center, name: name, object: parent) { [weak self] in self?.synchronize() }
            }
            // Remember the frame only when the user finishes moving or resizing. Observing every
            // didMove/didResize also fires for frames set here, which loops through synchronize().
            if let panel {
                observe(center, name: NSWindow.didEndLiveResizeNotification, object: panel) { [weak self] in self?.rememberUserFrame() }
                observe(center, name: NSWindow.didResizeNotification, object: panel) { [weak self] in self?.applyLiveScale() }
                panel.onDragEnded = { [weak self] in self?.rememberUserFrame() }
            }
            observe(center, name: NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.synchronize() }
            observe(center, name: NSApplication.didHideNotification) { [weak self] in self?.dismiss() }
            observe(center, name: NSWindow.willCloseNotification, object: parent) { [weak self] in self?.dismiss() }
            observe(NSWorkspace.shared.notificationCenter, name: NSWorkspace.willSleepNotification) { [weak self] in self?.dismiss() }
        }

        /// Scales the content with the panel while the user drags a resize edge. Only the SwiftUI scale changes;
        /// the frame stays with AppKit, so this cannot feed back into `setFrame` through `synchronize()`.
        private func applyLiveScale() {
            guard let panel, panel.inLiveResize, let host else { return }
            let unscaledWidth = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: 1).unscaledSize.width
            host.rootView = AnyView(HGSSGameShell(onClose: { [weak self] in self?.dismiss() }, dualScreen: dualScreen,
                                                  displayScale: panel.frame.width / unscaledWidth) { content })
        }

        private func rememberUserFrame() {
            guard let panel, panel.isVisible else { return }
            let unscaledWidth = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: 1).unscaledSize.width
            PetDisplayPreferences.savePanel(frame: panel.frame, baseScale: baseScale, unscaledWidth: unscaledWidth)
            synchronize()
        }

        private func observe(_ center: NotificationCenter, name: Notification.Name, object: Any? = nil,
                             action: @escaping @MainActor () -> Void) {
            let observer = center.addObserver(forName: name, object: object, queue: .main) { _ in
                MainActor.assumeIsolated { action() }
            }
            observers.append((center, observer))
        }

        private func dismiss() {
            hide()
            if isPresented.wrappedValue { isPresented.wrappedValue = false }
        }

        private func hide() {
            if let panel { panel.parent?.removeChildWindow(panel) }
            panel?.orderOut(nil)
            removeMonitors()
        }

        private func removeMonitors() {
            if let localMonitor { NSEvent.removeMonitor(localMonitor) }
            if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
            localMonitor = nil
            globalMonitor = nil
            for (center, observer) in observers { center.removeObserver(observer) }
            observers.removeAll()
        }

        func dispose() {
            disposed = true
            hide()
            host = nil
            panel = nil
        }
    }
}

private final class PanelAnchorView: NSView {
    var onWindowChange: (() -> Void)?
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); onWindowChange?() }
    // The invisible presenter must never intercept pet clicks or drag gestures.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class PixelGamePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// The shell's title bar (minus its ? and close buttons) moves the panel.
    var dragRegionHeight: CGFloat = 0
    var dragRegionTrailingInset: CGFloat = 0
    var onDragEnded: (@MainActor () -> Void)?

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: HGSSGameShell<AnyView>.size),
                   styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        animationBehavior = .none
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, isInDragRegion(event.locationInWindow) {
            performDrag(with: event)
            onDragEnded?()
            return
        }
        super.sendEvent(event)
    }

    private func isInDragRegion(_ point: NSPoint) -> Bool {
        let bounds = contentView?.bounds ?? .zero
        return point.y >= bounds.maxY - dragRegionHeight && point.x < bounds.maxX - dragRegionTrailingInset
    }
}
