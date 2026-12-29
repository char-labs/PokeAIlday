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
        // The panel is its own window, so it takes the asset bundle along (the app's is the default; tests set theirs).
        coordinator.content = AnyView(content.environment(\.hgssAssetBundle, context.environment.hgssAssetBundle))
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
        var content = AnyView(EmptyView()) { didSet { rootIsCurrent = false } }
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
        /// The panel's zoom now and this screen's range, for ⌘+/⌘−/⌘0.
        private var zoom: CGFloat = 1
        private var zoomLimits: ClosedRange<CGFloat> = PetDisplayPreferences.panelZoomRange
        private var isApplyingLayout = false
        private var lastAppliedOrigin: CGPoint?
        /// Top-left the panel opened at or the user last moved it to. Size changes (menu ↔ PC/battle) are placed from
        /// here and only clamped onto the screen, so a taller screen pushed up to fit does not leave the menu raised.
        private var restingTopLeft: CGPoint?
        /// The host already shows `content` at `appliedScale`. Pet moves call `synchronize()` too; rebuilding the root
        /// there re-laid out the whole game screen on every walking step.
        private var rootIsCurrent = false
        private var appliedScale: CGFloat?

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
            // Whole-pixel steps keep pictures and text even; an edge-dragged size stays as dragged.
            let zoom = PetDisplayPreferences.openingZoom(baseScale: base, backing: screen.backingScaleFactor, limits: limits)
            let scale = base * zoom
            self.zoom = zoom
            let metrics = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: scale)
            let view = AnyView(HGSSGameShell(onClose: { [weak self] in self?.dismiss() },
                                           dualScreen: dualScreen, displayScale: scale) { content })
            if let host {
                if !rootIsCurrent || appliedScale != scale { host.rootView = view }
            } else {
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
            rootIsCurrent = true
            appliedScale = scale
            guard let panel else { return }
            let wasVisible = panel.isVisible
            // The panel is its own window, not a child of the pet, so moving or scaling the pet never moves it.
            // Its position is chosen only when it opens; while open it keeps its own top-left corner.
            let topLeft = wasVisible ? restingTopLeft ?? CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
                                     : PetDisplayPreferences.panelTopLeft()
            let frame = topLeft.map {
                PetDisplayPreferences.frame(topLeft: $0, size: metrics.size, visibleFrame: screen.visibleFrame)
            } ?? PixelPanelPlacement.frame(anchor: rect, size: metrics.size, visibleFrame: screen.visibleFrame)
            panel.contentAspectRatio = metrics.size
            // Same bounds the zoom keeps within; a released resize keeps its size.
            zoomLimits = limits
            panel.contentMinSize = NSSize(width: unscaled.width * base * limits.lowerBound, height: unscaled.height * base * limits.lowerBound)
            panel.contentMaxSize = NSSize(width: unscaled.width * base * limits.upperBound, height: unscaled.height * base * limits.upperBound)
            panel.widthRange = unscaled.width * base * limits.lowerBound...unscaled.width * base * limits.upperBound
            panel.resizeArea = screen.visibleFrame
            panel.dragRegionHeight = 36 * scale
            panel.dragRegionTrailingInset = 100 * scale
            if !panel.isResizing {
                // While open, leave the frame alone unless the size really changed (zoom or menu/battle switch).
                // Re-placing it on every pet move let sub-point rounding walk the panel across the screen.
                let sameSize = previousSize.map { abs($0.width - frame.width) < 1 && abs($0.height - frame.height) < 1 } ?? false
                if !(wasVisible && sameSize), panel.frame != frame {
                    panel.setFrame(frame, display: false)
                }
                // The host is the content view, so resizing it resizes the window; never during a user resize.
                host?.setFrameSize(metrics.size)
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

        /// Scales the content with the panel while the user drags a resize edge. Only the SwiftUI scale changes;
        /// the frame stays with AppKit, so this cannot feed back into `setFrame` through `synchronize()`.
        private func applyLiveScale() {
            guard let panel, panel.isResizing, let host else { return }
            let unscaledWidth = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: 1).unscaledSize.width
            host.rootView = AnyView(HGSSGameShell(onClose: { [weak self] in self?.dismiss() }, dualScreen: dualScreen,
                                                  displayScale: panel.frame.width / unscaledWidth) { content })
        }

        /// Title-bar drags run in the window server (`performDrag` returns before the drop), so moves are saved here.
        private func rememberUserMove() {
            guard !isApplyingLayout, let panel, panel.isVisible, !panel.isResizing else { return }
            let origin = panel.frame.origin
            // The window server can report the rounded origin after the layout pass.
            if let lastAppliedOrigin, abs(origin.x - lastAppliedOrigin.x) <= 1, abs(origin.y - lastAppliedOrigin.y) <= 1 { return }
            let unscaledWidth = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: 1).unscaledSize.width
            PetDisplayPreferences.savePanel(zoom: panel.frame.width / (unscaledWidth * baseScale), frame: panel.frame)
            lastAppliedOrigin = origin
            restingTopLeft = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
        }

        /// ⌘+/⌘−/⌘0 from the panel's top-left corner, as a browser zooms its page.
        private func applyZoom(_ command: PanelZoomCommand) {
            guard let panel, panel.isVisible, !panel.isResizing else { return }
            let next = PetDisplayPreferences.steppedZoom(zoom, by: command, baseScale: baseScale, backing: panel.screen?.backingScaleFactor ?? panel.backingScaleFactor, limits: zoomLimits)
            guard abs(next - zoom) > 0.0001 else { return }
            PetDisplayPreferences.savePanel(zoom: next, frame: panel.frame, dragged: false)
            synchronize()
        }

        private func rememberUserFrame() {
            guard let panel, panel.isVisible else { return }
            let unscaledWidth = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: 1).unscaledSize.width
            PetDisplayPreferences.savePanel(zoom: panel.frame.width / (unscaledWidth * baseScale), frame: panel.frame, dragged: true)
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

@MainActor enum PixelGamePanelVisibility {
    static var current: AnalyticsPanelVisibility {
        let panel = NSApp.windows.first { $0 is PixelGamePanel && $0.isVisible }
        return AnalyticsPanelVisibility(isOpen: panel != nil, isUncovered: panel?.occlusionState.contains(.visible) == true)
    }
}

private final class PixelGamePanel: NSPanel {
    // Under XCTest the panel must not take the keyboard from whoever is typing on this Mac.
    override var canBecomeKey: Bool { NSClassFromString("XCTestCase") == nil }
    override var canBecomeMain: Bool { false }
    /// The shell's title bar (minus its ? and close buttons) moves the panel.
    var dragRegionHeight: CGFloat = 0
    var dragRegionTrailingInset: CGFloat = 0
    /// Edge resizes stay within the widths the saved zoom can represent.
    var widthRange: ClosedRange<CGFloat> = 0...CGFloat.greatestFiniteMagnitude
    /// Edge resizes stop at this screen's visible area (menu bar and Dock excluded).
    var resizeArea = CGRect.infinite
    /// AppKit's resize band on a borderless window is only ~2pt wide, so edges within this band resize here.
    private let resizeEdge: CGFloat = 8
    private var isEdgeResizing = false
    private var showsResizeCursor = false
    var onEdgeResize: (@MainActor () -> Void)?
    var onEdgeResizeEnded: (@MainActor () -> Void)?
    var isResizing: Bool { inLiveResize || isEdgeResizing }

    private struct Edges: OptionSet {
        let rawValue: Int
        static let left = Edges(rawValue: 1), right = Edges(rawValue: 2), bottom = Edges(rawValue: 4), top = Edges(rawValue: 8)
    }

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
        _ = Self.setsCursorInBackground
    }

    /// The panel never activates PokeAIlday, and the window server ignores `NSCursor.set()` from an inactive app, so the
    /// edge band kept the arrow while another app was active (macOS 14 VM, 2026-12-14). This private window-server
    /// switch lets a background app set the cursor; if the symbols are missing, the cursor changes only while active.
    private static let setsCursorInBackground: Void = {
        typealias MainConnection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let main = dlsym(handle, "CGSMainConnectionID"), let set = dlsym(handle, "CGSSetConnectionProperty") else { return }
        let connection = unsafeBitCast(main, to: MainConnection.self)()
        _ = unsafeBitCast(set, to: SetProperty.self)(connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }()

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

    private static func resizeCursor(for edges: Edges) -> NSCursor? {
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
        // macOS 14 has no public diagonal cursor; these are the ones AppKit shows at a window's corners there
        // (present on macOS 14.8 and 27). Without them a corner falls back to the left-right cursor.
        let diagonal = edges == [.top, .left] || edges == [.bottom, .right] ? "_windowResizeNorthWestSouthEastCursor"
            : edges == [.top, .right] || edges == [.bottom, .left] ? "_windowResizeNorthEastSouthWestCursor" : nil
        if let diagonal, NSCursor.responds(to: NSSelectorFromString(diagonal)),
           let cursor = NSCursor.perform(NSSelectorFromString(diagonal))?.takeUnretainedValue() as? NSCursor {
            return cursor
        }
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

    private func resizeEdges(at point: NSPoint) -> Edges {
        let bounds = contentView?.bounds ?? .zero
        var edges: Edges = []
        if point.x < resizeEdge { edges.insert(.left) } else if point.x > bounds.maxX - resizeEdge { edges.insert(.right) }
        if point.y < resizeEdge { edges.insert(.bottom) } else if point.y > bounds.maxY - resizeEdge { edges.insert(.top) }
        return edges
    }

    /// Resizes with the aspect ratio kept and the opposite edge fixed until the mouse is released.
    private func trackEdgeResize(_ edges: Edges) {
        let start = frame, startPoint = NSEvent.mouseLocation, aspect = start.width / start.height
        isEdgeResizing = true
        defer {
            isEdgeResizing = false
            onEdgeResizeEnded?()
        }
        while let event = nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), event.type == .leftMouseDragged {
            let point = NSEvent.mouseLocation
            let dx = edges.contains(.left) ? startPoint.x - point.x : edges.contains(.right) ? point.x - startPoint.x : nil
            let dy = edges.contains(.bottom) ? startPoint.y - point.y : edges.contains(.top) ? point.y - startPoint.y : nil
            // A corner follows whichever axis moved further.
            let grow = [dx, dy.map { $0 * aspect }].compactMap { $0 }.max { abs($0) < abs($1) } ?? 0
            // Keeps the top edge unless dragging it.
            setFrame(PetDisplayPreferences.edgeResizeFrame(start: start, proposedWidth: start.width + grow,
                                                           fromLeft: edges.contains(.left), fromTop: edges.contains(.top),
                                                           slidesX: dx == nil, slidesY: dy == nil,
                                                           widthRange: widthRange, visibleFrame: resizeArea), display: true)
            onEdgeResize?()
        }
    }

    private func isInDragRegion(_ point: NSPoint) -> Bool {
        let bounds = contentView?.bounds ?? .zero
        return point.y >= bounds.maxY - dragRegionHeight && point.y < bounds.maxY - resizeEdge
            && point.x >= resizeEdge && point.x < bounds.maxX - dragRegionTrailingInset
    }
}
