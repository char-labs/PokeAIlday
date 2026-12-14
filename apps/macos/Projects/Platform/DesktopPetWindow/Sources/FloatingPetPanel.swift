import AppKit
import SwiftUI

/// While the game panel is key, a click on the pet would otherwise only make the pet key and be dropped.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

public final class FloatingPetPanel: NSPanel {
    /// Above the Dock (which sits above every app window), so a pet standing on or beside the Dock can be seen and
    /// dragged. Still below the menu bar. The game panel (`PixelGamePanelPresenter`) stays one level higher.
    static let petLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)

    private var mouseDown: (pointer: CGPoint, origin: CGPoint)?
    private var isDragging = false
    private var edgePlacement: (frame: CGRect, visibleScreen: CGRect)?
    private var walk: WindowEdgeWalk?
    private var fallSpeed: CGFloat? {
        didSet { if fallSpeed == nil { fallDrift = 0; leapTakeOff = nil } }
    }
    /// Sideways speed of a leap off a window edge, and when it leaves the ground after its crouch.
    private var fallDrift: CGFloat = 0
    private var leapTakeOff: TimeInterval?
    private var floorWalk: PetRoam?
    private var dockJump: DockJump?
    private var hopStart: TimeInterval?
    private var nextHop: TimeInterval?
    /// The top edge of the window or Dock the pet stood on when its size last changed. Growing around the centre
    /// sinks the feet below it, so the drop that follows may still land there.
    private var resizeFoothold: CGFloat?
    private var walkingTimer: Timer?
    private var lastWindowLookup = -Double.infinity
    private var lastStep: TimeInterval = 0
    private var visibleWindows: [WindowEdgeWalk.Target] = []
    private var walkingRight: Bool?

    /// The pet's own walking direction. Nil restores the original sprite orientation.
    public var onWalkingDirectionChange: (Bool?) -> Void = { _ in }
    /// A jump starts now: it crouches for `DockJump.crouch`, then stays in the air for the given time. The sprite
    /// squashes and stretches along with it.
    public var onJump: (TimeInterval) -> Void = { _ in }
    public static let jumpCrouch = DockJump.crouch

    public var allowsWalking = false {
        didSet {
            guard allowsWalking != oldValue else { return }
            edgePlacement = nil
            walk = nil
            floorWalk = nil
            dockJump = nil
            hopStart = nil
            resizeFoothold = nil
            fallSpeed = allowsWalking ? 0 : nil
            if !allowsWalking { reportWalkingDirection(nil) }
            lastWindowLookup = -.infinity
            updateWalkingTimer()
        }
    }
    public var isRoamingActive = false {
        didSet {
            guard isRoamingActive != oldValue else { return }
            if isRoamingActive { lastWindowLookup = -.infinity }
            updateWalkingTimer()
        }
    }
    /// Visible sprite bounds relative to the panel. Nil pauses automatic movement.
    public var walkingBounds: CGRect? {
        didSet { updateWalkingTimer() }
    }

    // Read only public window geometry. Never capture pixels or request a window title.
    var windowList = {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    }
    var walkingWindows: ([[String: Any]]) -> [WindowEdgeWalk.Target] = WindowEdgeWalk.visibleWindows
    var walkingWindowBounds: (CGWindowID) -> CGRect? = WindowEdgeWalk.visibleBounds
    var missesWindowEdge = { Int.random(in: 0..<5) < 2 }
    var hasBottomDock = DockFoothold.isPresent(on:)
    var dockShelf: (NSScreen) -> CGRect? = DockFoothold.bounds(on:)
    /// A full-screen app's Space has no Dock, but the screen's visible frame still keeps the Dock's inset.
    var isFullScreenSpace = DockFoothold.isFullScreenSpace(on:windows:)
    /// Read with the window scan, so the per-frame walk doesn't list windows again.
    private var inFullScreenSpace = false
    var hopInterval: () -> TimeInterval = { .random(in: 8...20) }

    /// Top padding above the visible pet and its current alerts, in window points.
    public var topContentInset: CGFloat = 0 {
        didSet {
            guard let screen = petScreen else { return }
            let origin = limitTop(frame.origin, size: frame.size, on: screen)
            if origin != frame.origin { setFrameOrigin(origin) }
        }
    }

    /// Empty room under the pet's feet (or its nameplate), in window points. The window's lower edge may sink
    /// this far below the screen floor so the pet stands on the floor instead of floating above it.
    public var bottomContentInset: CGFloat = 0 {
        didSet {
            guard bottomContentInset != oldValue, let screen = petScreen else { return }
            let floor = walkingArea(on: screen).minY + surfaceGap(on: screen)
            // A pet on the old floor, or pushed under the new one, moves to the new floor.
            if frame.minY <= floor - oldValue + 0.5 || frame.minY < floor - bottomContentInset {
                setFrameOrigin(CGPoint(x: frame.minX, y: floor - bottomContentInset))
            } else if allowsWalking, mouseDown == nil, walk == nil, fallSpeed == nil {
                // Shrinking around the centre lifts the feet; let the pet drop back.
                floorWalk = nil
                fallSpeed = 0
                updateWalkingTimer()
            }
        }
    }

    public override func setFrameOrigin(_ point: NSPoint) {
        let proposed = CGRect(origin: point, size: frame.size)
        // The transparent margin may extend beyond the screen while the pet is fully visible.
        // AppKit can asynchronously reposition this window after a move; keep the app's
        // requested edge position until the next move, resize, or display layout change.
        if allowsWalking, let visible = (displayContainingPet(in: proposed) ?? screen)?.visibleFrame,
           !visible.contains(proposed) {
            edgePlacement = (proposed, visible)
        } else {
            edgePlacement = nil
        }
        super.setFrameOrigin(point)
    }

    /// A new size (mini pet, ⌘+/⌘−) is applied around the pet's centre, which lifts or sinks its feet. An unlocked
    /// pet drops again from there and lands on the floor or the window edge below it (2026-11-28 report).
    public override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        edgePlacement = nil
        let resized = frameRect.size != frame.size
        let edge = walk.flatMap { walk in visibleWindows.first { $0.id == walk.windowID }?.bounds.maxY }
        super.setFrame(frameRect, display: flag)
        guard resized, allowsWalking, mouseDown == nil else { return }
        resizeFoothold = edge ?? resizeFoothold
        walk = nil
        floorWalk = nil
        dockJump = nil
        hopStart = nil
        fallSpeed = 0
        updateWalkingTimer()
    }

    // At a display seam AppKit can assign the transparent panel to the neighbouring
    // display even when the visible Pokémon is wholly on this one.
    private func displayContainingPet(in rect: CGRect) -> NSScreen? {
        let centre = walkingBounds.map { CGPoint(x: rect.minX + $0.midX, y: rect.minY + $0.midY) }
            ?? CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(centre) }
    }

    public var petScreen: NSScreen? { displayContainingPet(in: frame) ?? screen ?? NSScreen.main }

    private func surfaceGap(on screen: NSScreen) -> CGFloat {
        allowsWalking ? 2 / screen.backingScaleFactor : 0
    }

    /// Where walking happens: with a bottom Dock the floor is the screen's lower edge beside the Dock, and the Dock
    /// itself is a foothold (`DockFoothold`). Other Dock positions and a hidden Dock keep the visible frame.
    private func walkingArea(on screen: NSScreen) -> CGRect {
        var area = screen.visibleFrame
        if inFullScreenSpace || hasBottomDock(screen) {
            area.size.height += area.minY - screen.frame.minY
            area.origin.y = screen.frame.minY
        }
        return area
    }

    public func positioningArea(on screen: NSScreen) -> CGRect {
        var area = screen.visibleFrame
        let inset = bottomContentInset - surfaceGap(on: screen)
        area.origin.y -= inset
        area.size.height += inset
        if topContentInset > 0 {
            let menuBarOverlap = min(12, max(0, screen.frame.maxY - area.maxY))
            area.size.height += topContentInset + menuBarOverlap
        }
        return area
    }

    public override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        if let placed = edgePlacement, placed.frame.size == frameRect.size,
           NSScreen.screens.contains(where: { $0.visibleFrame == placed.visibleScreen }) {
            return placed.frame
        }
        var constrained = super.constrainFrameRect(frameRect, to: screen)
        // AppKit can omit the screen when moving a visible window across displays.
        let destination = displayContainingPet(in: frameRect) ?? screen ?? self.screen
        if let destination {
            constrained.origin.y = max(constrained.minY, limitTop(frameRect.origin, size: frameRect.size, on: destination).y)
        }
        return constrained
    }

    /// `content` gets the panel itself. On macOS 14 the hosting view runs the first `onChange(initial:)` while the
    /// panel is still being created, before the caller has stored it, so callbacks must reach this panel directly
    /// (2026-12-14: the walking bounds never arrived and an unlocked pet never fell).
    public init<Content: View>(content: (FloatingPetPanel) -> Content) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 112, height: 112),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = FloatingPetPanel.petLevel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = false
        contentView = FirstMouseHostingView(rootView: content(self))
        setFrameOrigin(NSPoint(x: 110, y: 32))
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.standAgain() }
        }
        // A resized, hidden or shown Dock changes the visible frame. An idle pet does not rescan, so without this it
        // kept floating at the old Dock height (Sonoma, 2026-12-14 report).
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.standAgain() }
        }
    }

    /// The pet shows on every Space, but the windows and the Dock under it are the new Space's (2026-11-28 request),
    /// and the Dock may have changed size: stand on the Dock if it is now under the pet, otherwise fall onto
    /// whatever is below.
    func standAgain() {
        guard allowsWalking, mouseDown == nil, let body = walkingBounds, let screen = petScreen else { return }
        walk = nil
        floorWalk = nil
        dockJump = nil
        hopStart = nil
        resizeFoothold = nil
        refreshVisibleWindows(now: ProcessInfo.processInfo.systemUptime, on: screen)
        let centre = frame.minX + body.midX
        if let dock = visibleWindows.first(where: { $0.id == DockFoothold.id })?.bounds,
           (dock.minX...dock.maxX).contains(centre), frame.minY + body.minY < dock.maxY {
            fallSpeed = nil
            climbDock(dock, x: frame.minX, body: body, on: screen)
        } else {
            fallSpeed = 0
        }
        updateWalkingTimer()
    }

    /// A click makes the pet the key window (without activating the app), so ⌘Q reaches the app after clicking it.
    public override var canBecomeKey: Bool { true }

    public override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            walkingTimer?.invalidate()
            walkingTimer = nil
            mouseDown = (screenPoint(for: event), frame.origin)
            isDragging = false
            super.sendEvent(event)
        case .leftMouseDragged, .leftMouseUp:
            // Read the event position before forwarding it or moving the window.
            let pointer = screenPoint(for: event)
            super.sendEvent(event)
            if let mouseDown {
                let dx = pointer.x - mouseDown.pointer.x
                let dy = pointer.y - mouseDown.pointer.y
                if isDragging || (event.type == .leftMouseDragged && hypot(dx, dy) >= 5) {
                    isDragging = true
                    walk = nil
                    fallSpeed = nil
                    floorWalk = nil
                    dockJump = nil
                    hopStart = nil
                    resizeFoothold = nil
                    let desired = CGPoint(x: mouseDown.origin.x + dx, y: mouseDown.origin.y + dy)
                    let destination = NSScreen.screens.first { $0.frame.contains(pointer) } ?? screen
                    setFrameOrigin(destination.map { limitTop(desired, size: frame.size, on: $0) } ?? desired)
                }
            }
            if event.type == .leftMouseUp {
                if isDragging, allowsWalking {
                    fallSpeed = 0
                    lastWindowLookup = -.infinity
                }
                mouseDown = nil
                isDragging = false
                updateWalkingTimer()
            }
        default:
            super.sendEvent(event)
        }
    }

    private var shouldStep: Bool {
        allowsWalking && walkingBounds != nil && mouseDown == nil
            && (fallSpeed != nil || dockJump != nil || (isRoamingActive && (walk != nil || floorWalk != nil)))
    }

    private func updateWalkingTimer() {
        guard shouldStep else {
            walkingTimer?.invalidate()
            walkingTimer = nil
            return
        }
        guard walkingTimer == nil else { return }
        lastStep = ProcessInfo.processInfo.systemUptime
        walkingTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.stepWalking(now: ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    func stepWalking(now: TimeInterval) {
        guard shouldStep, var body = walkingBounds,
              let screen = petScreen else { return }
        // Include the air below the feet in the landing bounds on window edges.
        let gap = surfaceGap(on: screen)
        body.origin.y -= gap
        body.size.height += gap
        let elapsed = min(0.1, max(0, now - lastStep))
        lastStep = now
        if let jump = dockJump {
            let point = jump.position(at: now)
            placePet(x: point.x, y: point.y, on: screen)
            guard jump.isFinished(at: now) else { return }
            dockJump = nil
            if jump.landsOnDock, let dock = visibleWindows.first(where: { $0.id == DockFoothold.id })?.bounds {
                walk = WindowEdgeWalk(windowID: DockFoothold.id, x: point.x - dock.minX)
            } else if jump.landsOnDock {
                fallSpeed = 0 // The Dock went away mid-jump.
            } else {
                floorWalk = PetRoam(x: point.x)
            }
            updateWalkingTimer()
            return
        }
        let area = walkingArea(on: screen)
        if var floorWalk {
            var left = area.minX - body.minX
            var right = max(left, area.maxX - body.maxX)
            // The floor runs under a bottom Dock, so look for it while walking there too (the Dock may have moved).
            if now - lastWindowLookup >= 0.25 { refreshVisibleWindows(now: now, on: screen) }
            if let dock = visibleWindows.first(where: { $0.id == DockFoothold.id })?.bounds {
                let start = frame.minX
                if (dock.minX...dock.maxX).contains(start + body.midX) {
                    // Already behind the Dock (it appeared or moved here): climb onto the shelf.
                    climbDock(dock, x: start, body: body, on: screen)
                    return
                }
                // Beside the Dock the whole body stays clear of it; walking into its side climbs onto it.
                let leftOfDock = start + body.midX < dock.midX
                // It takes off a little way short of the Dock rather than from right against its side.
                let floorY = area.minY + gap - bottomContentInset, top = dock.maxY - body.minY
                let climb = Self.dockClimb(from: floorY, to: top, bodyWidth: body.width)
                if leftOfDock { right = max(left, min(right, dock.minX - body.maxX - climb.gap)) } else { left = min(right, max(left, dock.maxX - body.minX + climb.gap)) }
                // Compare the walk's own x: the window origin snaps to whole points, and at 0.5 pt a frame the
                // snapped origin can already sit past a Dock end between points.
                let before = floorWalk.x
                let x = floorWalk.advance(in: left...right, elapsed: elapsed * hopPace(floorWalk, now: now))
                let reachedSide = leftOfDock ? before < right && x >= right : before > left && x <= left
                if reachedSide && floorWalk.walkingRight == leftOfDock {
                    // Walking towards the Dock's side: hop up onto it at `DockJump.takeOffAngle`, landing at least
                    // `dockLandingInset` in from its end and never past its other end.
                    let run = climb.run
                    let onDock = dock.minX - body.minX...max(dock.minX - body.minX, dock.maxX - body.maxX)
                    let landing = min(max(leftOfDock ? x + run : x - run, onDock.lowerBound), onDock.upperBound)
                    startDockJump(from: CGPoint(x: x, y: frame.minY), to: CGPoint(x: landing, y: top),
                                  onDock: true, now: now)
                    return
                }
                self.floorWalk = floorWalk
                if let direction = floorWalk.walkingRight { reportWalkingDirection(direction) }
                placePet(x: x, y: area.minY + gap - bottomContentInset + walkingLift(distance: floorWalk.distance) + hopLift(now: now),
                         on: screen)
                return
            }
            let x = floorWalk.advance(in: left...right, elapsed: elapsed * hopPace(floorWalk, now: now))
            self.floorWalk = floorWalk
            if let direction = floorWalk.walkingRight { reportWalkingDirection(direction) }
            placePet(x: x, y: area.minY + gap - bottomContentInset + walkingLift(distance: floorWalk.distance) + hopLift(now: now),
                     on: screen)
            return
        }
        if now - lastWindowLookup >= 0.25 {
            refreshVisibleWindows(now: now, on: screen)
        } else if let walk, walk.windowID != DockFoothold.id,
                  let index = visibleWindows.firstIndex(where: { $0.id == walk.windowID }) {
            // Follow the supporting window every tick. Other windows only need an occasional scan for occlusion.
            if let bounds = walkingWindowBounds(walk.windowID) {
                visibleWindows[index] = .init(id: walk.windowID, bounds: bounds)
            } else {
                refreshVisibleWindows(now: now, on: screen)
            }
        }
        let topLimit = positioningArea(on: screen).maxY - frame.height
        if var walk {
            if let index = visibleWindows.firstIndex(where: { $0.id == walk.windowID }) {
                let target = visibleWindows[index]
                let centre = target.bounds.minX + walk.x + body.midX
                if let range = WindowEdgeWalk.support(target, in: visibleWindows[..<index], around: centre,
                                                      area: area, body: body, topLimit: topLimit) {
                    let onDock = target.id == DockFoothold.id
                    // The Dock is left by a hop (below), never by walking off its end.
                    let dropRange = onDock ? range
                        : WindowEdgeWalk.dropRange(bounds: target.bounds, supported: range, body: body, area: area)
                    let start = target.bounds.minX + walk.x
                    let x = walk.advance(bounds: target.bounds, originRange: range, elapsed: elapsed * hopPace(walk.roam, now: now),
                                         dropRange: dropRange, missesEdge: missesWindowEdge)
                    // Reaching the Dock's end in the middle of a leg means the pet wanted to go further: hop down
                    // to the floor beside it, if there is floor there.
                    let atLeft = start > range.lowerBound && x <= range.lowerBound && walk.walkingRight == false
                    let atRight = start < range.upperBound && x >= range.upperBound && walk.walkingRight == true
                    // Leave at `DockJump.takeOffAngle`, far enough that the whole body clears the Dock's corner
                    // before dropping below its top and lands at least `dockJumpGap` away from its side.
                    let floorY = area.minY + gap - bottomContentInset
                    let run = max(DockJump.run(from: frame.minY, to: floorY), body.width + Self.dockJumpGap,
                                  body.width / (2 * DockJump.peak(from: frame.minY, to: floorY)))
                    let floorX = atLeft ? x - run : x + run
                    if onDock, atLeft || atRight, floorX + body.minX >= area.minX, floorX + body.maxX <= area.maxX {
                        self.walk = nil
                        startDockJump(from: CGPoint(x: x, y: frame.minY),
                                      to: CGPoint(x: floorX, y: floorY), onDock: false, now: now)
                        return
                    }
                    let y = target.bounds.maxY - body.minY
                    let bob = walkingLift(distance: walk.distance) + hopLift(now: now)
                    if let direction = walk.walkingRight { reportWalkingDirection(direction) }
                    placePet(x: x, y: min(y + bob, area.maxY - body.maxY), on: screen)
                    if !range.contains(x) && (x <= dropRange.lowerBound || x >= dropRange.upperBound) {
                        self.walk = nil
                        hopStart = nil
                        leap(right: x >= dropRange.upperBound, now: now)
                    } else {
                        self.walk = walk
                    }
                    return
                }
            }
            self.walk = nil
            hopStart = nil
            fallSpeed = 0
        }
        guard let speed = fallSpeed else { return }
        if let takeOff = leapTakeOff {
            guard now >= takeOff else { return }
            leapTakeOff = nil
        }
        let floor = area.minY + gap - bottomContentInset
        let nextSpeed = min(speed + Self.gravity * elapsed, 1_000)
        let nextY = max(floor, frame.minY - (speed + nextSpeed) * elapsed / 2)
        let feet = frame.minY + body.minY
        var x = frame.minX
        if fallDrift != 0 {
            let left = area.minX - body.minX
            x = min(max(x + fallDrift * elapsed, left), max(left, area.maxX - body.maxX))
        }
        var landing: WindowEdgeWalk.Target?
        for (index, target) in visibleWindows.enumerated() {
            let edge = target.bounds.maxY
            let reach = abs(edge - (resizeFoothold ?? -.infinity)) <= 0.5 ? edge : feet
            guard edge <= reach, edge >= nextY + body.minY, edge > (landing?.bounds.maxY ?? -.infinity),
                  x >= target.bounds.minX - body.minX, x <= target.bounds.maxX - body.maxX else { continue }
            if WindowEdgeWalk.support(target, in: visibleWindows[..<index], around: x + body.midX,
                                      area: area, body: body, topLimit: topLimit)?.contains(x) == true {
                landing = target
            }
        }
        if let landing {
            walk = WindowEdgeWalk(windowID: landing.id, x: x - landing.bounds.minX)
            fallSpeed = nil
            resizeFoothold = nil
            placePet(x: x, y: landing.bounds.maxY - body.minY, on: screen)
            updateWalkingTimer()
            return
        }
        fallSpeed = nextY > floor ? nextSpeed : nil
        if fallSpeed == nil { resizeFoothold = nil }
        // Reaching the floor under a bottom Dock's end: stand on the Dock, or step out beside it. Idle pets stop
        // stepping after this, so it cannot wait for the floor walk.
        if fallSpeed == nil, let dock = visibleWindows.first(where: { $0.id == DockFoothold.id })?.bounds,
           x + body.maxX > dock.minX, x + body.minX < dock.maxX {
            if (dock.minX...dock.maxX).contains(x + body.midX) {
                climbDock(dock, x: x, body: body, on: screen)
                updateWalkingTimer()
                return
            }
            x = x + body.midX < dock.midX ? dock.minX - body.maxX : dock.maxX - body.minX
        }
        if fallSpeed == nil { floorWalk = PetRoam(x: x) }
        placePet(x: x, y: nextY, on: screen)
        if fallSpeed == nil { updateWalkingTimer() }
    }

    /// Room between the body and the Dock's side when the pet takes off for it or lands beside it (2026-11-28 request:
    /// jump from a little way off, and don't land right against the Dock).
    static let dockJumpGap: CGFloat = 20
    /// How far onto the Dock the pet lands from its end.
    static let dockLandingInset: CGFloat = 12

    /// A climb onto the Dock: how far from its side the body takes off, and how far it travels. The 60° arc reaches the
    /// Dock's top only after `clearance` of its run, so the gap grows to keep the body off the Dock's corner, and the
    /// run grows so the pet still lands `dockLandingInset` onto the Dock.
    static func dockClimb(from floorY: CGFloat, to top: CGFloat, bodyWidth: CGFloat) -> (gap: CGFloat, run: CGFloat) {
        let clearance = DockJump.clearance(from: floorY, to: top)
        let run = max(DockJump.run(from: floorY, to: top), (bodyWidth + dockLandingInset + 1) / (1 - clearance),
                      dockJumpGap + bodyWidth + dockLandingInset)
        return (max(dockJumpGap, clearance * run + 1), run)
    }

    static let gravity: CGFloat = 900
    /// Take-off speed of a leap off a window edge: it rises a Dock jump's height above the edge.
    static let leapSpeed = sqrt(2 * gravity * 18)

    /// 2026-12-14 request: a pet walking off a window's edge leaps outward along a parabola ("점프해서 포물선 그리면서")
    /// instead of dropping straight down. It crouches, takes off at `DockJump.takeOffAngle`, and keeps moving outward
    /// until it lands on a window, the Dock or the floor.
    private func leap(right: Bool, now: TimeInterval) {
        fallSpeed = -Self.leapSpeed
        fallDrift = (right ? 1 : -1) * Self.leapSpeed / tan(DockJump.takeOffAngle * .pi / 180)
        leapTakeOff = now + DockJump.crouch
        onJump(2 * Self.leapSpeed / Self.gravity)
        reportWalkingDirection(right)
    }

    private func startDockJump(from start: CGPoint, to end: CGPoint, onDock: Bool, now: TimeInterval) {
        floorWalk = nil
        hopStart = nil
        dockJump = DockJump(start: start, end: end, startTime: now, landsOnDock: onDock)
        onJump(dockJump!.duration)
        reportWalkingDirection(end.x > start.x)
        updateWalkingTimer()
    }

    private func climbDock(_ dock: CGRect, x: CGFloat, body: CGRect, on screen: NSScreen) {
        let x = min(max(x, dock.minX - body.minX), max(dock.minX - body.minX, dock.maxX - body.maxX))
        floorWalk = nil
        walk = WindowEdgeWalk(windowID: DockFoothold.id, x: x - dock.minX)
        placePet(x: x, y: dock.maxY - body.minY, on: screen)
    }

    /// A hop while walking (2026-11-28): the Dock hop's arc and timing on level ground, 28 pt high (asked to go higher
    /// than the Dock hop's 18), carried forward at `hopPace(at:)` times the walking speed. It starts only with room left in
    /// the current leg, so the pet never turns in the air.
    private static let hop = DockJump(start: .zero, end: .zero, startTime: 0, landsOnDock: false, height: 28)
    static var hopTotal: TimeInterval { hop.total }
    /// Walking speed multiplier through a hop: it eases off while crouching, then rises and falls smoothly in the air
    /// (π + 1 at the top, 3 on average), so the pet carries about 36 pt forward without a sudden change of pace.
    static func hopPace(at elapsed: TimeInterval) -> Double {
        if elapsed < DockJump.crouch { return 1 - 0.6 * sin(.pi * elapsed / DockJump.crouch) }
        let air = min(1, (elapsed - DockJump.crouch) / hop.duration)
        return 1 + .pi * sin(.pi * air)
    }

    private func hopPace(_ motion: PetRoam, now: TimeInterval) -> Double {
        if let hopStart, !Self.hop.isFinished(at: now - hopStart) { return Self.hopPace(at: now - hopStart) }
        hopStart = nil
        guard let next = nextHop else { nextHop = now + hopInterval(); return 1 }
        guard now >= next, motion.walkingRight != nil, let destination = motion.destination,
              abs(destination - motion.x) >= PetRoam.speed * 3 * Self.hop.total else { return 1 }
        hopStart = now
        nextHop = now + Self.hop.total + hopInterval()
        onJump(Self.hop.duration)
        return Self.hopPace(at: 0)
    }

    private func hopLift(now: TimeInterval) -> CGFloat {
        hopStart.map { Self.hop.position(at: now - $0).y } ?? 0
    }

    private func walkingLift(distance: CGFloat) -> CGFloat {
        (1 - cos(distance * .pi / 6)) * 0.9
    }

    private func reportWalkingDirection(_ direction: Bool?) {
        guard walkingRight != direction else { return }
        walkingRight = direction
        onWalkingDirectionChange(direction)
    }

    private func refreshVisibleWindows(now: TimeInterval, on screen: NSScreen) {
        lastWindowLookup = now
        // The Dock sits above every window, so it goes first and hides window edges behind it.
        let windows = windowList()
        inFullScreenSpace = isFullScreenSpace(screen, windows)
        let dock = inFullScreenSpace ? nil
            : dockShelf(screen).map { WindowEdgeWalk.Target(id: DockFoothold.id, bounds: $0) }
        // A resized Dock grows or shrinks around the screen centre: keep the pet where it is on screen instead of
        // carrying it along like a moved window. A pet whose middle is past a shorter Dock's end falls at once.
        if let walk, walk.windowID == DockFoothold.id,
           let old = visibleWindows.first(where: { $0.id == DockFoothold.id }), old.bounds != dock?.bounds {
            let centre = frame.minX + (walkingBounds?.midX ?? frame.width / 2)
            if let dock, (dock.bounds.minX...dock.bounds.maxX).contains(centre) {
                self.walk = WindowEdgeWalk(windowID: DockFoothold.id, x: frame.minX - dock.bounds.minX)
            } else {
                self.walk = nil
                fallSpeed = 0
            }
        }
        visibleWindows = (dock.map { [$0] } ?? []) + walkingWindows(windows)
    }

    private func placePet(x: CGFloat, y: CGFloat, on screen: NSScreen) {
        let scale = screen.backingScaleFactor
        let origin = CGPoint(x: (x * scale).rounded() / scale, y: (y * scale).rounded() / scale)
        let constrained = limitTop(origin, size: frame.size, on: screen)
        if constrained != frame.origin { setFrameOrigin(constrained) }
    }

    private func screenPoint(for event: NSEvent) -> CGPoint {
        event.cgEvent?.unflippedLocation ?? convertPoint(toScreen: event.locationInWindow)
    }

    private func limitTop(_ origin: CGPoint, size: CGSize, on screen: NSScreen) -> CGPoint {
        CGPoint(x: origin.x, y: min(origin.y, positioningArea(on: screen).maxY - size.height))
    }
}

/// A hop between the floor and a bottom Dock, like a ledge jump: a parabola that rises `height` above the higher
/// end, so the pet clears the Dock's corner instead of passing behind it.
struct DockJump {
    let start: CGPoint
    let end: CGPoint
    let startTime: TimeInterval
    let landsOnDock: Bool
    var height: CGFloat = 18
    /// Time in the air. The jump starts with a `crouch` on the ground (2026-11-28: "자연스러운 점프").
    var duration: TimeInterval { landsOnDock ? 0.45 : 0.4 }
    static let crouch: TimeInterval = 0.08
    var total: TimeInterval { Self.crouch + duration }

    func isFinished(at now: TimeInterval) -> Bool { now - startTime >= total }

    /// Dock jumps leave the ground at this angle (2026-11-28 request: "60도 각도로 점프하게 해줘", up and down). Before,
    /// the pet rose straight up to the Dock's top and only then moved sideways, which looked like 90°.
    static let takeOffAngle: CGFloat = 60

    /// Share of the air time spent rising: y(t) is a parabola from `startY` up to `height` above the higher end.
    static func peak(from startY: CGFloat, to endY: CGFloat, height: CGFloat = 18) -> CGFloat {
        let top = max(startY, endY) + height
        let a = sqrt(top - startY), b = sqrt(top - endY)
        return a / (a + b)
    }

    /// Sideways distance that makes the jump leave at `takeOffAngle`: x moves evenly through the air, so the take-off
    /// slope is y'(0) / x'(0) = 2 (top − start) / (peak × distance).
    static func run(from startY: CGFloat, to endY: CGFloat, height: CGFloat = 18) -> CGFloat {
        let rise = max(startY, endY) + height - startY
        return 2 * rise / (peak(from: startY, to: endY, height: height) * tan(takeOffAngle * .pi / 180))
    }

    /// Share of a climb's sideways run covered before it reaches the higher end's height.
    static func clearance(from startY: CGFloat, to endY: CGFloat, height: CGFloat = 18) -> CGFloat {
        let top = max(startY, endY) + height
        return peak(from: startY, to: endY, height: height) * (1 - sqrt(height / (top - startY)))
    }

    func position(at now: TimeInterval) -> CGPoint {
        let t = CGFloat(min(1, max(0, (now - startTime - Self.crouch) / duration)))
        // y(0) = start, y(1) = end, peak `height` above the higher end.
        let top = max(start.y, end.y) + height
        let peak = Self.peak(from: start.y, to: end.y, height: height)
        let y = t <= peak ? top - (top - start.y) * pow(1 - t / peak, 2) : top - (top - end.y) * pow((t - peak) / (1 - peak), 2)
        // Like a thrown body, it moves sideways at an even speed the whole time it is in the air.
        return CGPoint(x: start.x + (end.x - start.x) * t, y: y)
    }
}

struct PetRoam {
    /// Walking speed in points per second.
    static let speed: CGFloat = 30
    private static let legLength: ClosedRange<CGFloat> = 120...300
    private(set) var x: CGFloat
    private(set) var distance: CGFloat = 0
    private(set) var destination: CGFloat?
    private(set) var walkingRight: Bool?

    mutating func advance(in range: ClosedRange<CGFloat>, elapsed: TimeInterval,
                          dropRange: ClosedRange<CGFloat>? = nil, missesEdge: () -> Bool = { false }) -> CGFloat {
        let movement = dropRange ?? range
        x = min(max(x, movement.lowerBound), movement.upperBound)
        if let destination { self.destination = min(max(destination, movement.lowerBound), movement.upperBound) }
        if destination == nil || destination == x {
            let minimum = Self.legLength.lowerBound
            let left = x - range.lowerBound
            let right = range.upperBound - x
            let goLeft = left >= minimum && right >= minimum ? Bool.random() : left > right
            let available = goLeft ? left : right
            let length = CGFloat.random(in: Self.legLength)
            let edge = goLeft ? range.lowerBound : range.upperBound
            let drop = goLeft ? movement.lowerBound : movement.upperBound
            if length >= available {
                destination = edge != drop && missesEdge() ? drop : edge
            } else {
                destination = x + (goLeft ? -length : length)
            }
        }
        guard let destination else { return x }
        let delta = destination - x
        let step = min(abs(delta), Self.speed * elapsed)
        if step > 0 { walkingRight = delta > 0 }
        x = step >= abs(delta) ? destination : x + (delta < 0 ? -step : step)
        distance += step
        return x
    }
}

struct WindowEdgeWalk {
    struct Target {
        let id: CGWindowID
        let bounds: CGRect
    }

    let windowID: CGWindowID
    private var motion: PetRoam
    var x: CGFloat { motion.x }
    var distance: CGFloat { motion.distance }
    var walkingRight: Bool? { motion.walkingRight }
    var roam: PetRoam { motion }

    init(windowID: CGWindowID, x: CGFloat) {
        self.windowID = windowID
        motion = PetRoam(x: x)
    }

    /// Only the exposed part of a window's top edge can support the sprite.
    static func support(_ target: Target, in foreground: ArraySlice<Target>, around centre: CGFloat,
                        area: CGRect, body: CGRect, topLimit: CGFloat) -> ClosedRange<CGFloat>? {
        let edge = target.bounds.maxY
        guard edge - body.minY >= area.minY, edge + body.height <= area.maxY,
              edge - body.minY <= topLimit else { return nil }
        var left = max(target.bounds.minX, area.minX)
        var right = min(target.bounds.maxX, area.maxX)
        for window in foreground where window.bounds.minY < edge && window.bounds.maxY >= edge {
            let bounds = window.bounds
            if bounds.minX < centre && centre < bounds.maxX { return nil }
            if bounds.maxX <= centre { left = max(left, bounds.maxX) }
            if bounds.minX >= centre { right = min(right, bounds.minX) }
        }
        let firstOrigin = left - body.minX
        let lastOrigin = right - body.maxX
        guard lastOrigin - firstOrigin >= 12 else { return nil }
        return firstOrigin...lastOrigin
    }

    /// An overstep is possible at a physical window edge if the sprite can fit past it on the display.
    static func dropRange(bounds: CGRect, supported: ClosedRange<CGFloat>, body: CGRect, area: CGRect) -> ClosedRange<CGFloat> {
        let leftDrop = bounds.minX - body.midX - 1
        let rightDrop = bounds.maxX - body.midX + 1
        let left = supported.lowerBound == bounds.minX - body.minX && leftDrop + body.minX >= area.minX
            ? leftDrop : supported.lowerBound
        let right = supported.upperBound == bounds.maxX - body.maxX && rightDrop + body.maxX <= area.maxX
            ? rightDrop : supported.upperBound
        return left...right
    }

    mutating func advance(bounds: CGRect, originRange: ClosedRange<CGFloat>, elapsed: TimeInterval,
                          dropRange: ClosedRange<CGFloat>? = nil, missesEdge: () -> Bool = { false }) -> CGFloat {
        let left = originRange.lowerBound - bounds.minX
        let right = originRange.upperBound - bounds.minX
        let relativeDrop = dropRange.map { ($0.lowerBound - bounds.minX)...($0.upperBound - bounds.minX) }
        return bounds.minX + motion.advance(in: left...right, elapsed: elapsed, dropRange: relativeDrop, missesEdge: missesEdge)
    }

    static func visibleBounds(id: CGWindowID) -> CGRect? {
        // This API takes raw window IDs as CFArray values, without CFNumber boxing or retain callbacks.
        var value = UnsafeRawPointer(bitPattern: UInt(id))
        let ids = CFArrayCreate(nil, &value, 1, nil)
        guard let windows = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]],
              let entry = windows.first, entry[kCGWindowIsOnscreen as String] as? Bool == true,
              let top = NSScreen.screens.first?.frame.maxY else { return nil }
        return bounds(of: entry, screenTop: top)
    }

    /// Windows this low are toolbar strips or empty overlays (an untitled 47 pt Chrome window sat invisible over a
    /// terminal), not surfaces a person sees; the pet neither stands on them nor treats them as covering others.
    static let minimumFootholdHeight: CGFloat = 60

    static func isFoothold(_ bounds: CGRect) -> Bool { bounds.height > minimumFootholdHeight }

    static func visibleWindows(_ windows: [[String: Any]]) -> [Target] {
        guard let top = NSScreen.screens.first?.frame.maxY else { return [] }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return windows.compactMap { entry in
            guard entry[kCGWindowLayer as String] as? Int == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                  let id = entry[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = Self.bounds(of: entry, screenTop: top), isFoothold(bounds) else { return nil }
            return Target(id: id, bounds: bounds)
        }
    }

    private static func bounds(of entry: [String: Any], screenTop: CGFloat) -> CGRect? {
        guard let dictionary = entry[kCGWindowBounds as String] as? [String: CGFloat],
              let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
              !bounds.isEmpty else { return nil }
        return CGRect(x: bounds.minX, y: screenTop - bounds.maxY, width: bounds.width, height: bounds.height)
    }
}

/// The bottom Dock's shelf, estimated from public Dock preferences (no accessibility permission). Measured with
/// the accessibility API on macOS 27: tiles are 0.988 × `tilesize` + 2.42 pt apart (35 → 37, 19 → 21.19) unless
/// the Dock shrinks to fit, a separator is 0.45 tile and the shelf adds 0.2 tile of padding. The shelf's top is a
/// tile pitch + 22 pt above the screen's bottom (21.19 → 43 pt). The visible frame kept the larger Dock's inset
/// after the Dock was made smaller, so it only caps the height. Minimised windows and magnification are not counted,
/// so the estimate can be a tile short per minimised window.
enum DockFoothold {
    static let id = CGWindowID.max

    /// A Dock this short is hidden (auto-hide leaves a few points) or not at the bottom.
    private static let minimumHeight: CGFloat = 8

    private static let preferences = UserDefaults(suiteName: "com.apple.dock")

    static func isPresent(on screen: NSScreen) -> Bool {
        screen.visibleFrame.minY - screen.frame.minY > minimumHeight && preferences != nil
    }

    static func bounds(on screen: NSScreen) -> CGRect? {
        let height = screen.visibleFrame.minY - screen.frame.minY
        guard height > minimumHeight else { return nil }
        // The Dock writes these from its own process; re-read them so a resized Dock is seen on the next scan.
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        guard let dock = preferences else { return nil }
        let pinned = (dock.array(forKey: "persistent-apps") as? [[String: Any]]) ?? []
        let pinnedIDs = Set(pinned.compactMap { ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String })
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != "com.apple.finder"
                && !pinnedIDs.contains($0.bundleIdentifier ?? "")
        }.count
        let showsRecents = dock.object(forKey: "show-recents") as? Bool ?? true
        let recent = (dock.array(forKey: "recent-apps") ?? []).count
        let recents = showsRecents ? max(running, min(3, recent)) : 0
        let tiles = 1 + pinned.count + (showsRecents ? recents : running) + (dock.array(forKey: "persistent-others") ?? []).count + 1
        let tileSize = dock.object(forKey: "tilesize") as? CGFloat ?? 48
        let shelf = size(tileSize: tileSize, tiles: tiles, separators: recents > 0 ? 2 : 1, maximum: screen.frame.width)
        return CGRect(x: screen.frame.midX - shelf.width / 2, y: screen.frame.minY,
                      width: shelf.width, height: min(height, shelf.height))
    }

    /// Another app's window covers the whole screen, menu bar included (beside a camera housing, everything below it):
    /// only a full-screen window does that.
    static func isFullScreenSpace(on screen: NSScreen, windows: [[String: Any]]) -> Bool {
        guard let top = NSScreen.screens.first?.frame.maxY else { return false }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return windows.contains { entry in
            guard entry[kCGWindowLayer as String] as? Int == 0,
                  entry[kCGWindowOwnerPID as String] as? Int32 != ownPID,
                  let dictionary = entry[kCGWindowBounds as String] as? [String: CGFloat],
                  let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary) else { return false }
            return coversScreen(bounds, screen: screen.frame, primaryTop: top, cameraHousing: screen.safeAreaInsets.top)
        }
    }

    /// Whether window `bounds` (display coordinates, origin at the primary screen's top left) cover `screen`. A
    /// full-screen window on a display with a camera housing starts below the housing, so that strip is not required.
    static func coversScreen(_ bounds: CGRect, screen: CGRect, primaryTop: CGFloat, cameraHousing: CGFloat) -> Bool {
        let full = CGRect(x: screen.minX, y: primaryTop - screen.maxY + cameraHousing,
                          width: screen.width, height: screen.height - cameraHousing)
        return bounds.insetBy(dx: -1, dy: -1).contains(full)
    }

    static func size(tileSize: CGFloat, tiles: Int, separators: Int, maximum: CGFloat) -> CGSize {
        let units = CGFloat(tiles) + 0.45 * CGFloat(separators) + 0.2
        let pitch = min(0.988 * tileSize + 2.42, maximum / units)
        return CGSize(width: pitch * units, height: pitch + 22)
    }
}
