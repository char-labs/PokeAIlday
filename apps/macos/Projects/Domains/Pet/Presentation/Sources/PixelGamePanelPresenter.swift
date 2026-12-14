import PetDomain
import AppKit
import SwiftUI

extension View {
    func pixelGamePanel<PanelContent: View>(isPresented: Binding<Bool>, dualScreen: Bool = false,
                                           keepsWaitingPanelOpen: Bool = false,
                                           @ViewBuilder content: () -> PanelContent) -> some View {
        background(PixelGamePanelPresenter(isPresented: isPresented, dualScreen: dualScreen, keepsWaitingPanelOpen: keepsWaitingPanelOpen, content: content()))
    }
}

private struct PixelGamePanelPresenter<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let dualScreen: Bool
    let keepsWaitingPanelOpen: Bool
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
        coordinator.dismissesOnOutsideClick = !dualScreen && !keepsWaitingPanelOpen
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
        var dismissesOnOutsideClick = true
        weak var anchor: PanelAnchorView?
        private var panel: PixelGamePanel?
        private var host: NSHostingView<AnyView>?
        private var localMonitor: Any?
        private var globalMonitor: Any?
        private var observers: [(NotificationCenter, NSObjectProtocol)] = []
        private var disposed = false
        private var baseScale: CGFloat = 0.625
        /// The game screen's zoom now (the fitted one while the window is dragged larger) and this screen's range.
        private var zoom: CGFloat = 1
        private var zoomLimits: ClosedRange<CGFloat> = PetDisplayPreferences.panelZoomRange
        /// A window size the user dragged, kept while the panel stays open on the same (menu or two-screen) content.
        private var draggedSize: (size: CGSize, dualScreen: Bool)?
        private var isApplyingLayout = false
        private var lastAppliedOrigin: CGPoint?
        /// Top-left the panel opened at or the user last moved it to. Size changes (menu ↔ PC/battle) are placed from
        /// here and only clamped onto the screen, so a taller screen pushed up to fit does not leave the menu raised.
        private var restingTopLeft: CGPoint?

        init(isPresented: Binding<Bool>) { self.isPresented = isPresented }

        func synchronize() {
            guard !disposed, !isApplyingLayout else { return }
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
            // AppKit can post move notifications while applying size constraints or rounding the requested frame.
            isApplyingLayout = true
            defer { isApplyingLayout = false }
            let previousSize = panel?.frame.size
            let base = dualScreen ? HGSSBattlePanelMetrics.scale(visibleSize: screen.visibleFrame.size) : 0.625
            baseScale = base
            let unscaled = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: 1).unscaledSize
            let limits = PetDisplayPreferences.zoomLimits(baseScale: base, unscaled: unscaled, visibleFrame: screen.visibleFrame)
            zoomLimits = limits
            let dragged = panel?.isVisible == true && draggedSize?.dualScreen == dualScreen ? draggedSize?.size : nil
            if dragged == nil { draggedSize = nil }
            zoom = dragged.map { PetDisplayPreferences.fittedZoom(windowSize: $0, baseScale: base, unscaled: unscaled, limits: limits) }
                ?? PetDisplayPreferences.clampedZoom(PetDisplayPreferences.panelZoom(), baseScale: base,
                                                     unscaled: unscaled, visibleFrame: screen.visibleFrame)
            let scale = base * zoom
            let metrics = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: scale)
            let windowSize = dragged ?? metrics.size
            let view = shellView(scale: scale, windowSize: windowSize)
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
            // The panel is its own window, not a child of the pet, so moving or scaling the pet never moves it.
            // Its position is chosen only when it opens; while open it keeps its own top-left corner.
            let topLeft = wasVisible ? restingTopLeft ?? CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
                                     : PetDisplayPreferences.panelTopLeft()
            let frame = topLeft.map {
                PetDisplayPreferences.frame(topLeft: $0, size: windowSize, visibleFrame: screen.visibleFrame)
            } ?? PixelPanelPlacement.frame(anchor: rect, size: windowSize, visibleFrame: screen.visibleFrame)
            // Width and height resize separately (browser-like); the game screen is never smaller than the zoom range.
            let minimum = NSSize(width: unscaled.width * base * limits.lowerBound, height: unscaled.height * base * limits.lowerBound)
            panel.contentMinSize = minimum
            panel.contentMaxSize = screen.visibleFrame.size
            panel.minimumSize = minimum
            panel.resizeArea = screen.visibleFrame
            // The margin above and beside a dragged-larger screen moves the panel like a title bar.
            let margin = CGSize(width: (windowSize.width - metrics.size.width) / 2, height: (windowSize.height - metrics.size.height) / 2)
            panel.dragRegionHeight = margin.height + 36 * scale
            panel.dragRegionTrailingInset = margin.width + 100 * scale
            if !panel.isResizing {
                // While open, leave the frame alone unless the size really changed (zoom or menu/battle switch).
                // Re-placing it on every pet move let sub-point rounding walk the panel across the screen.
                let sameSize = previousSize.map { abs($0.width - frame.width) < 1 && abs($0.height - frame.height) < 1 } ?? false
                if !(wasVisible && sameSize), panel.frame != frame {
                    panel.setFrame(frame, display: false)
                }
                // The host is the content view, so resizing it resizes the window; never during a user resize.
                host?.setFrameSize(windowSize)
                host?.layoutSubtreeIfNeeded()
            }
            if !wasVisible {
                // The saved corner, not the clamped frame: a battle that opens the panel is taller and pushed up,
                // and the menu after it must return to where the user left the panel.
                restingTopLeft = topLeft ?? CGPoint(x: frame.minX, y: frame.maxY)
                installMonitors(parent: parent)
                panel.makeKeyAndOrderFront(nil)
            }
            if !panel.isResizing { lastAppliedOrigin = panel.frame.origin }
        }

        private func installMonitors(parent: NSWindow) {
            removeMonitors()
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
                guard let self else { return event }
                if NSApp.modalWindow != nil { return event }
                if event.type == .keyDown {
                    guard event.window === self.panel || event.window === parent else { return event }
                    if let command = PanelZoomShortcut.command(for: event) {
                        if event.window === self.panel { self.applyZoom(command) }
                        return nil
                    }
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
                if self.dismissesOnOutsideClick { self.dismiss() }
                return event
            }
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                guard NSApp.modalWindow == nil else { return }
                guard let self, self.dismissesOnOutsideClick, !Self.isAnotherPokeAIlday(at: NSEvent.mouseLocation) else { return }
                self.dismiss()
            }
            let center = NotificationCenter.default
            // The visible panel has its own position. Walking on the same display must not relayout it.
            for name in [NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification] {
                observe(center, name: name, object: parent) { [weak self] in self?.synchronize() }
            }
            // Remember user moves and resizes. A move only saves (no synchronize()), so frames set here cannot loop.
            if let panel {
                observe(center, name: NSWindow.didEndLiveResizeNotification, object: panel) { [weak self] in self?.rememberUserFrame() }
                observe(center, name: NSWindow.didResizeNotification, object: panel) { [weak self] in self?.applyLiveScale() }
                observe(center, name: NSWindow.didMoveNotification, object: panel) { [weak self] in self?.rememberUserMove() }
                panel.onEdgeResize = { [weak self] in self?.applyLiveScale() }
                panel.onEdgeResizeEnded = { [weak self] in self?.rememberUserFrame() }
            }
            observe(center, name: NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.synchronize() }
            observe(center, name: NSApplication.didHideNotification) { [weak self] in self?.dismiss() }
            observe(center, name: NSWindow.willCloseNotification, object: parent) { [weak self] in self?.dismiss() }
            observe(NSWorkspace.shared.notificationCenter, name: NSWorkspace.willSleepNotification) { [weak self] in self?.dismiss() }
        }

        /// The game screen at `scale`, centred in a window that may be larger than it.
        private func shellView(scale: CGFloat, windowSize: CGSize) -> AnyView {
            let size = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: scale).size
            let shell = HGSSGameShell(onClose: { [weak self] in self?.dismiss() }, dualScreen: dualScreen, displayScale: scale) { content }
            return AnyView(HGSSGameShellMargin(isVisible: windowSize.width - size.width >= 1 || windowSize.height - size.height >= 1) { shell })
        }

        /// Fits the game screen to the panel while the user drags a resize edge. Only the SwiftUI scale changes;
        /// the frame stays with AppKit, so this cannot feed back into `setFrame` through `synchronize()`.
        private func applyLiveScale() {
            guard let panel, panel.isResizing, let host else { return }
            let unscaled = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: 1).unscaledSize
            zoom = PetDisplayPreferences.fittedZoom(windowSize: panel.frame.size, baseScale: baseScale, unscaled: unscaled, limits: zoomLimits)
            host.rootView = shellView(scale: baseScale * zoom, windowSize: panel.frame.size)
        }

        /// ⌘+/⌘−/⌘0: the next zoom step with the window fitted to the game screen again.
        private func applyZoom(_ command: PanelZoomCommand) {
            guard let panel, panel.isVisible, !panel.isResizing else { return }
            let next = PetDisplayPreferences.steppedZoom(zoom, by: command, limits: zoomLimits)
            guard abs(next - zoom) > 0.0001 || draggedSize != nil else { return }
            draggedSize = nil
            PetDisplayPreferences.savePanel(zoom: next, frame: panel.frame)
            synchronize()
        }

        /// Title-bar drags run in the window server (`performDrag` returns before the drop), so moves are saved here.
        private func rememberUserMove() {
            guard !isApplyingLayout, let panel, panel.isVisible, !panel.isResizing else { return }
            let origin = panel.frame.origin
            // The window server can report the rounded origin after the layout pass.
            if let lastAppliedOrigin, abs(origin.x - lastAppliedOrigin.x) <= 1, abs(origin.y - lastAppliedOrigin.y) <= 1 { return }
            PetDisplayPreferences.savePanel(zoom: zoom, frame: panel.frame)
            lastAppliedOrigin = origin
            restingTopLeft = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
        }

        private func rememberUserFrame() {
            guard let panel, panel.isVisible else { return }
            let unscaled = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: 1).unscaledSize
            zoom = PetDisplayPreferences.fittedZoom(windowSize: panel.frame.size, baseScale: baseScale, unscaled: unscaled, limits: zoomLimits)
            draggedSize = (panel.frame.size, dualScreen)
            PetDisplayPreferences.savePanel(zoom: zoom, frame: panel.frame)
            restingTopLeft = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
            synchronize()
        }

        /// A click on another copy of the app (the Debug build beside the installed one) is not outside: both
        /// panels stay open to trade or battle on one Mac. Reads only the clicked window's owner, never its contents.
        static func isAnotherPokeAIlday(at point: NSPoint) -> Bool {
            let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
            guard number > 0,
                  let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(number)) as? [[String: Any]])?.first,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t else { return false }
            return isPokeAIlday(bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
        }

        static func isPokeAIlday(bundleID: String?) -> Bool {
            bundleID.map { $0 == "com.pokeailday.macos" || $0.hasPrefix("com.pokeailday.macos.") } ?? false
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
            restingTopLeft = nil
            draggedSize = nil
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
    /// Edge resizes keep at least this size, the smallest zoom's game screen.
    var minimumSize = CGSize.zero
    /// Edge resizes stop at this screen's visible area (menu bar and Dock excluded).
    var resizeArea = CGRect.infinite
    /// AppKit's resize band on a borderless window is only ~2pt wide, so edges within this band resize here.
    private let resizeEdge: CGFloat = 8
    private var isEdgeResizing = false
    private var showsResizeCursor = false
    var onEdgeResize: (@MainActor () -> Void)?
    var onEdgeResizeEnded: (@MainActor () -> Void)?
    var isResizing: Bool { inLiveResize || isEdgeResizing }

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: HGSSGameShell<AnyView>.size),
                   styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = false
        // One level above the pet (Dock + 1, FloatingPetPanel.petLevel), so the panel stays on top without being the
        // pet's child window.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 2)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        animationBehavior = .none
        // Set explicitly so transparent corner and edge pixels still reach the panel instead of the app behind it.
        ignoresMouseEvents = false
    }

    /// Tracks the pointer even while the panel is not key, so the edge band can show a resize cursor.
    override var contentView: NSView? {
        didSet {
            contentView?.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited,
                                                                                .activeAlways, .inVisibleRect],
                                                        owner: self))
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard !isResizing else { return }
        let edges = resizeEdges(at: event.locationInWindow)
        if let cursor = Self.resizeCursor(for: edges) {
            cursor.set()
            showsResizeCursor = true
        } else if showsResizeCursor {
            NSCursor.arrow.set()
            showsResizeCursor = false
        }
    }

    override func mouseExited(with event: NSEvent) {
        guard showsResizeCursor, !isResizing else { return }
        NSCursor.arrow.set()
        showsResizeCursor = false
    }

    private static func resizeCursor(for edges: PanelResizeEdges) -> NSCursor? {
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition? = switch edges {
            case [.top, .left]: .topLeft
            case [.top, .right]: .topRight
            case [.bottom, .left]: .bottomLeft
            case [.bottom, .right]: .bottomRight
            case .top: .top
            case .bottom: .bottom
            case .left: .left
            case .right: .right
            default: nil
            }
            return position.map { NSCursor.frameResize(position: $0, directions: .all) }
        }
        if edges.isEmpty { return nil }
        return edges.isDisjoint(with: [.left, .right]) ? .resizeUpDown : .resizeLeftRight
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            let edges = resizeEdges(at: event.locationInWindow)
            if !edges.isEmpty { return trackEdgeResize(edges) }
            if isInDragRegion(event.locationInWindow) { return performDrag(with: event) }
        }
        super.sendEvent(event)
    }

    private func resizeEdges(at point: NSPoint) -> PanelResizeEdges {
        let bounds = contentView?.bounds ?? .zero
        var edges: PanelResizeEdges = []
        if point.x < resizeEdge { edges.insert(.left) } else if point.x > bounds.maxX - resizeEdge { edges.insert(.right) }
        if point.y < resizeEdge { edges.insert(.bottom) } else if point.y > bounds.maxY - resizeEdge { edges.insert(.top) }
        return edges
    }

    /// Moves only the dragged edges until the mouse is released, as a browser window does.
    private func trackEdgeResize(_ edges: PanelResizeEdges) {
        let start = frame, startPoint = NSEvent.mouseLocation
        isEdgeResizing = true
        defer {
            isEdgeResizing = false
            onEdgeResizeEnded?()
        }
        while let event = nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), event.type == .leftMouseDragged {
            let point = NSEvent.mouseLocation
            setFrame(PetDisplayPreferences.edgeResizeFrame(start: start, delta: CGVector(dx: point.x - startPoint.x, dy: point.y - startPoint.y),
                                                           edges: edges, minimumSize: minimumSize, visibleFrame: resizeArea), display: true)
            onEdgeResize?()
        }
    }

    private func isInDragRegion(_ point: NSPoint) -> Bool {
        let bounds = contentView?.bounds ?? .zero
        return point.y >= bounds.maxY - dragRegionHeight && point.y < bounds.maxY - resizeEdge
            && point.x >= resizeEdge && point.x < bounds.maxX - dragRegionTrailingInset
    }
}
