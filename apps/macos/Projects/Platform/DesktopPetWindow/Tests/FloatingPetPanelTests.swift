import AppKit
@testable import DesktopPetWindow
import SwiftUI
import Testing

@MainActor
struct FloatingPetPanelTests {
    @Test func shownPetCanOverlapTheMenuBarWithinItsTopLimit() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.close() }
        panel.setFrameOrigin(CGPoint(x: screen.frame.midX, y: screen.visibleFrame.minY + 32))
        panel.topContentInset = 40
        panel.orderFrontRegardless()
        let overlap = min(12, screen.frame.maxY - screen.visibleFrame.maxY)
        let x = panel.frame.midX
        let top = CGDisplayBounds(CGMainDisplayID()).height

        func send(_ type: CGEventType, y: CGFloat) throws {
            let event = try #require(CGEvent(mouseEventSource: nil, mouseType: type,
                mouseCursorPosition: CGPoint(x: x, y: top - y), mouseButton: .left))
            panel.sendEvent(try #require(NSEvent(cgEvent: event)))
        }

        try send(.leftMouseDown, y: panel.frame.minY + 20)
        try send(.leftMouseDragged, y: screen.frame.maxY - 2)
        try send(.leftMouseUp, y: screen.frame.maxY - 2)
        let expectedTop = screen.visibleFrame.maxY + overlap + 40
        #expect(panel.frame.maxY == expectedTop)
        let expectedFrame = CGRect(x: panel.frame.minX, y: expectedTop - panel.frame.height,
                                   width: panel.frame.width, height: panel.frame.height)
        #expect(panel.constrainFrameRect(expectedFrame, to: nil).maxY == expectedTop)
        panel.topContentInset = 12
        #expect(panel.frame.maxY == screen.visibleFrame.maxY + overlap + 12)
    }

    /// Report 2026-11-24: with the name and EXP bar hidden the pet floated above the screen floor.
    @Test func unlockedPetLeavesTwoDisplayPixelsBelowItsLowestContent() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        panel.walkingWindows = { _ in [] }
        panel.useDockShelf { _ in nil } // Independent of where this Mac's Dock is.
        panel.walkingBounds = CGRect(x: 30, y: 39, width: 28, height: 30)
        panel.bottomContentInset = 39
        let floor = screen.visibleFrame.minY
        panel.setFrameOrigin(CGPoint(x: screen.visibleFrame.midX, y: floor + 200))
        panel.allowsWalking = true
        for step in 1...200 { panel.stepWalking(now: ProcessInfo.processInfo.systemUptime + Double(step) / 30) }
        let gap = 2 / screen.backingScaleFactor
        #expect(panel.frame.minY == floor - 39 + gap)
        #expect(panel.positioningArea(on: screen).minY == floor - 39 + gap)
        // Showing the nameplate leaves less empty room: the pet on the floor rises with it.
        panel.bottomContentInset = 20
        #expect(panel.frame.minY == floor - 20 + gap)
    }

    @Test func droppingAtEitherBottomCornerKeepsThePetOnItsDisplay() throws {
        _ = NSApplication.shared
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        panel.walkingWindows = { _ in [] }
        panel.useDockShelf { _ in nil }
        panel.setContentSize(CGSize(width: 144, height: 156))
        panel.orderFrontRegardless()
        let primaryTop = try #require(NSScreen.screens.first).frame.maxY
        func mouse(_ type: CGEventType, at point: CGPoint) throws {
            let event = try #require(CGEvent(mouseEventSource: nil, mouseType: type,
                mouseCursorPosition: CGPoint(x: point.x, y: primaryTop - point.y), mouseButton: .left))
            panel.sendEvent(try #require(NSEvent(cgEvent: event)))
        }
        // Finish on the primary display so the test window does not leave another screen main.
        for screen in NSScreen.screens.reversed() {
            let area = screen.visibleFrame
            for body in [CGRect(x: 45, y: 40, width: 54, height: 58),
                         CGRect(x: 16, y: 20, width: 112, height: 112)] {
                panel.walkingBounds = body
                panel.bottomContentInset = 16
                for edge in [area.minX - body.minX, area.maxX - body.maxX] {
                    panel.isRoamingActive = false
                    panel.allowsWalking = false
                    panel.setFrameOrigin(CGPoint(x: area.midX, y: area.midY))
                    panel.allowsWalking = true
                    let grab = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
                    let drop = CGPoint(x: edge + panel.frame.width / 2, y: area.minY + 84)
                    try mouse(.leftMouseDown, at: grab)
                    try mouse(.leftMouseDragged, at: drop)
                    let held = panel.frame.origin
                    // AppKit delivers a second, same-size screen adjustment after a move at a seam.
                    let adjustment = panel.frame.offsetBy(dx: 0, dy: 52)
                    #expect(panel.constrainFrameRect(adjustment, to: screen).origin == held)
                    var now = ProcessInfo.processInfo.systemUptime
                    for _ in 0..<15 { now += 1.0 / 30; panel.stepWalking(now: now) }
                    #expect(panel.frame.origin == held)
                    try mouse(.leftMouseUp, at: drop)
                    let floor = area.minY + 2 / screen.backingScaleFactor - panel.bottomContentInset
                    var heights: [CGFloat] = [panel.frame.minY]
                    for _ in 0..<60 {
                        now += 1.0 / 30
                        panel.stepWalking(now: now)
                        heights.append(panel.frame.minY)
                    }
                    #expect(heights == heights.sorted(by: >))
                    #expect(panel.frame.minY == floor)
                    #expect(panel.frame.minX == edge)
                    panel.isRoamingActive = true
                    for _ in 0..<30 {
                        now += 1.0 / 30
                        panel.stepWalking(now: now)
                        #expect((floor ... floor + 2).contains(panel.frame.minY))
                    }
                    #expect(abs(panel.frame.minX - edge) > 20)
                }
            }
        }
    }

    /// 2026-11-28 report: switching an unlocked pet from the normal to the mini size left it floating where it was
    /// until it was dragged. The app shrinks the window around its centre, which lifts the feet; the content insets
    /// arrive before or after that resize.
    @Test(arguments: [false, true])
    func anUnlockedPetFallsBackToTheFloorAfterShrinkingToTheMiniSize(insetsFirst: Bool) throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.close() }
        panel.walkingWindows = { _ in [] }
        panel.useDockShelf { _ in nil }
        panel.setContentSize(CGSize(width: 144, height: 156))
        panel.walkingBounds = CGRect(x: 44, y: 39, width: 56, height: 60)
        panel.bottomContentInset = 39
        let floor = screen.visibleFrame.minY
        panel.setFrameOrigin(CGPoint(x: screen.visibleFrame.midX, y: floor + 200))
        panel.allowsWalking = true
        var now = ProcessInfo.processInfo.systemUptime
        for _ in 1...200 { now += 1.0 / 30; panel.stepWalking(now: now) }
        let gap = 2 / screen.backingScaleFactor
        #expect(panel.frame.minY == floor - 39 + gap)

        let mini = CGRect(x: panel.frame.midX - 42, y: panel.frame.midY - 54, width: 84, height: 108)
        func insets() {
            panel.walkingBounds = CGRect(x: 27, y: 30, width: 30, height: 28)
            panel.bottomContentInset = 30
        }
        if insetsFirst { insets() }
        panel.setFrame(mini, display: false)
        if !insetsFirst { insets() }
        for _ in 1...200 { now += 1.0 / 30; panel.stepWalking(now: now) }
        #expect(panel.frame.minY == floor - 30 + gap)
    }

    /// Same report, on a window: growing back from the mini size around the centre sank the feet below the window's
    /// top edge, and the pet fell through to the floor. It stays on the window it stood on, in both directions.
    @Test(arguments: [false, true], [false, true])
    func aPetOnAWindowStaysOnItWhenItsSizeChanges(grows: Bool, insetsFirst: Bool) throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        let area = screen.visibleFrame
        let shelf = WindowEdgeWalk.Target(id: 1, bounds: CGRect(x: area.midX - 250, y: area.minY + 200, width: 500, height: 300))
        panel.walkingWindows = { _ in [shelf] }
        panel.walkingWindowBounds = { $0 == shelf.id ? shelf.bounds : nil }
        panel.useDockShelf { _ in nil }
        let normal = (size: CGSize(width: 144, height: 156), body: CGRect(x: 44, y: 39, width: 56, height: 60), inset: CGFloat(39))
        let mini = (size: CGSize(width: 84, height: 108), body: CGRect(x: 27, y: 30, width: 30, height: 28), inset: CGFloat(30))
        let (from, to) = grows ? (mini, normal) : (normal, mini)
        panel.setContentSize(from.size)
        panel.walkingBounds = from.body
        panel.bottomContentInset = from.inset
        panel.setFrameOrigin(CGPoint(x: shelf.bounds.midX - from.body.midX, y: shelf.bounds.maxY + 60))
        panel.allowsWalking = true
        var now = ProcessInfo.processInfo.systemUptime
        for _ in 1...60 { now += 1.0 / 30; panel.stepWalking(now: now) }
        #expect(abs(panel.frame.minY + from.body.minY - shelf.bounds.maxY) <= 2)

        let resized = CGRect(x: panel.frame.midX - to.size.width / 2, y: panel.frame.midY - to.size.height / 2,
                             width: to.size.width, height: to.size.height)
        func insets() {
            panel.walkingBounds = to.body
            panel.bottomContentInset = to.inset
        }
        if insetsFirst { insets() }
        panel.setFrame(resized, display: false)
        if !insetsFirst { insets() }
        for _ in 1...60 { now += 1.0 / 30; panel.stepWalking(now: now) }
        #expect(abs(panel.frame.minY + to.body.minY - shelf.bounds.maxY) <= 2)
    }

    @Test func dragKeepsMouseDownAnchorThroughReversalsAndRelease() throws {
        _ = NSApplication.shared
        let panel = FloatingPetPanel.forTesting()
        defer { panel.close() }
        let origin = panel.frame.origin
        let down = CGPoint(x: origin.x + 56, y: origin.y + 53)
        let top = CGDisplayBounds(CGMainDisplayID()).height

        func send(_ type: CGEventType, dx: CGFloat, dy: CGFloat) throws {
            let event = try #require(CGEvent(
                mouseEventSource: nil, mouseType: type,
                mouseCursorPosition: CGPoint(x: down.x + dx, y: top - down.y - dy),
                mouseButton: .left
            ))
            panel.sendEvent(try #require(NSEvent(cgEvent: event)))
        }

        try send(.leftMouseDown, dx: 0, dy: 0)
        try send(.leftMouseDragged, dx: 2, dy: 1)
        #expect(panel.frame.origin == origin)
        for (dx, dy): (CGFloat, CGFloat) in [(34, 22), (160, 65), (38, 18), (145, 110), (2, 1)] {
            try send(.leftMouseDragged, dx: dx, dy: dy)
            #expect(panel.frame.origin == CGPoint(x: origin.x + dx, y: origin.y + dy))
        }
        try send(.leftMouseUp, dx: 26, dy: 23)
        let released = CGPoint(x: origin.x + 26, y: origin.y + 23)
        #expect(panel.frame.origin == released)
        try send(.leftMouseDragged, dx: 100, dy: 100)
        #expect(panel.frame.origin == released)
    }
    @Test func idleDropLandsAndRoamingStartsOnlyWithActivity() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer {
            panel.allowsWalking = false
            panel.close()
        }
        var directions: [Bool?] = []
        panel.onWalkingDirectionChange = { directions.append($0) }
        let base = CGPoint(x: screen.visibleFrame.minX + 40, y: screen.visibleFrame.minY + 40)
        let bounds = CGRect(x: base.x + 150, y: base.y, width: 340, height: 220)
        var windows: [WindowEdgeWalk.Target] = [.init(id: 91, bounds: bounds)]
        var fullScans = 0
        var windowListReads = 0
        panel.windowList = { windowListReads += 1; return [] }
        panel.walkingWindows = { _ in fullScans += 1; return windows }
        var dockGeometryReads = 0
        panel.dockShelf = { _ in dockGeometryReads += 1; return nil }
        panel.hasBottomDock = { _ in false }
        panel.walkingWindowBounds = { id in windows.first(where: { $0.id == id })?.bounds }
        let body = CGRect(x: 12, y: 12, width: 80, height: 66)
        panel.walkingBounds = body
        let top = try #require(NSScreen.screens.first).frame.maxY

        func drop(at point: CGPoint) throws {
            let origin = panel.frame.origin
            let down = CGPoint(x: origin.x + 50, y: origin.y + 50)
            for (type, location) in [(CGEventType.leftMouseDown, down), (.leftMouseDragged, point), (.leftMouseUp, point)] {
                let event = try #require(CGEvent(mouseEventSource: nil, mouseType: type,
                    mouseCursorPosition: CGPoint(x: location.x, y: top - location.y), mouseButton: .left))
                panel.sendEvent(try #require(NSEvent(cgEvent: event)))
            }
        }

        panel.setFrameOrigin(base)
        let landing = CGPoint(x: bounds.midX, y: bounds.maxY + 100)
        try drop(at: landing)
        let fixed = panel.frame.origin
        panel.stepWalking(now: ProcessInfo.processInfo.systemUptime + 1)
        #expect(panel.frame.origin == fixed)

        panel.allowsWalking = true
        panel.setFrameOrigin(base)
        try drop(at: landing)
        let now = ProcessInfo.processInfo.systemUptime
        panel.stepWalking(now: now + 0.1)
        #expect(panel.frame.minX == fixed.x)
        #expect(panel.frame.minY < fixed.y)
        #expect(panel.frame.minY + body.minY > bounds.maxY)

        for tick in 2...5 { panel.stepWalking(now: now + 0.1 * Double(tick)) }
        #expect(panel.frame.minX == fixed.x)
        #expect((panel.frame.minY + body.minY - bounds.maxY) * screen.backingScaleFactor == 2)
        #expect(directions.isEmpty)

        panel.isRoamingActive = true
        panel.stepWalking(now: now + 0.54)
        #expect(panel.frame.minX != fixed.x)
        #expect(directions == [panel.frame.minX > fixed.x])

        let moved = bounds.offsetBy(dx: 30, dy: 50)
        windows = [.init(id: 91, bounds: moved)]
        panel.stepWalking(now: now + 0.8)
        #expect(abs(panel.frame.minY + body.minY - moved.maxY - 2 / screen.backingScaleFactor) <= 2)
        let sprite = body.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
        #expect(moved.minX <= sprite.minX && moved.maxX >= sprite.maxX)

        let scansBeforeShake = fullScans
        for (time, delta) in [(0.84, 32.0), (0.88, -24.0)] {
            let shaken = moved.offsetBy(dx: 0, dy: delta)
            windows = [.init(id: 91, bounds: shaken)]
            panel.stepWalking(now: now + time)
            #expect(abs(panel.frame.minY + body.minY - shaken.maxY - 2 / screen.backingScaleFactor) <= 2)
        }
        #expect(fullScans == scansBeforeShake)
        #expect(windowListReads == fullScans && fullScans > 0)
        #expect(dockGeometryReads == fullScans)
        #expect(directions.count == 1)

        panel.walkingBounds = nil
        let paused = panel.frame.origin
        panel.stepWalking(now: now + 0.9)
        #expect(panel.frame.origin == paused)

        panel.walkingBounds = body
        windows = []
        for tick in 10...25 { panel.stepWalking(now: now + 0.1 * Double(tick)) }
        #expect(abs(panel.frame.minY - screen.visibleFrame.minY - 2 / screen.backingScaleFactor) <= 2)
        let floorX = panel.frame.minX
        for tick in 26...35 { panel.stepWalking(now: now + 0.1 * Double(tick)) }
        #expect(abs(panel.frame.minX - floorX) >= 25)
        #expect(abs(panel.frame.minY - screen.visibleFrame.minY - 2 / screen.backingScaleFactor) <= 2)

        panel.isRoamingActive = false
        let idle = panel.frame.origin
        panel.stepWalking(now: now + 3.6)
        #expect(panel.frame.origin == idle)

        panel.allowsWalking = false
        let pinned = panel.frame.origin
        panel.stepWalking(now: now + 4)
        #expect(panel.frame.origin == pinned)
        #expect(directions.last == .some(nil))
    }

    @Test func roamingCommitsToLongLegsAndTurnsInwardAtAnEdge() throws {
        let range: ClosedRange<CGFloat> = 0...700
        var walk = PetRoam(x: 350)
        let firstStep = walk.advance(in: range, elapsed: 0.1)
        let destination = try #require(walk.destination)
        #expect((120...300).contains(abs(destination - 350)))
        let nextStep = walk.advance(in: range, elapsed: 0.1)
        #expect(walk.destination == destination)
        #expect(abs(nextStep - destination) < abs(firstStep - destination))

        var edgeWalk = PetRoam(x: 700)
        #expect(edgeWalk.advance(in: range, elapsed: 0.1) == 697)
        #expect(edgeWalk.walkingRight == false)
        let inwardDestination = try #require(edgeWalk.destination)
        #expect((400...580).contains(inwardDestination))

        var narrowWalk = PetRoam(x: 45)
        #expect(narrowWalk.advance(in: 0...45, elapsed: 2) == 0)
        #expect(narrowWalk.walkingRight == false)
        #expect(narrowWalk.advance(in: 0...45, elapsed: 2) == 45)
        #expect(narrowWalk.walkingRight == true)
    }

    @Test func unlockingFallsPastNarrowWindowOntoLowerWindow() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer {
            panel.allowsWalking = false
            panel.close()
        }
        let area = screen.visibleFrame
        let x = area.midX
        let y = area.minY + 80
        let narrow = WindowEdgeWalk.Target(id: 1, bounds: CGRect(x: x - 40, y: y + 80, width: 80, height: 100))
        let lower = WindowEdgeWalk.Target(id: 2, bounds: CGRect(x: x - 200, y: y, width: 400, height: 80))
        panel.walkingWindows = { _ in [narrow, lower] }
        panel.walkingWindowBounds = { id in id == lower.id ? lower.bounds : nil }
        panel.walkingBounds = CGRect(x: 12, y: 12, width: 80, height: 66)
        panel.setFrameOrigin(CGPoint(x: x - 50, y: narrow.bounds.maxY + 64))
        panel.allowsWalking = true
        let now = ProcessInfo.processInfo.systemUptime
        for tick in 1...8 { panel.stepWalking(now: now + 0.1 * Double(tick)) }
        #expect(abs(panel.frame.minY + 12 - lower.bounds.maxY) <= 2)
        panel.allowsWalking = false
        let pinned = panel.frame.origin
        panel.stepWalking(now: now + 1)
        #expect(panel.frame.origin == pinned)
    }

    /// 2026-12-14 request: a pet walking past a window's edge leaps off along an arc ("점프해서 포물선 그리면서"),
    /// normal and mini alike: it rises above the edge first, keeps moving outward, and lands on the window below.
    @Test(arguments: [CGRect(x: 12, y: 12, width: 80, height: 66), CGRect(x: 30, y: 39, width: 28, height: 30)])
    func walkingOffAWindowEdgeLeapsAlongAnArc(body: CGRect) throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        let area = screen.visibleFrame
        let upper = WindowEdgeWalk.Target(id: 1, bounds: CGRect(x: area.midX - 110, y: area.minY + 300, width: 220, height: 80))
        let lower = WindowEdgeWalk.Target(id: 2, bounds: CGRect(x: area.midX - 400, y: area.minY + 50, width: 800, height: 80))
        let windows = [upper, lower]
        panel.walkingWindows = { _ in windows }
        panel.walkingWindowBounds = { id in windows.first { $0.id == id }?.bounds }
        panel.missesWindowEdge = { true }
        panel.hopInterval = { 1_000 }
        panel.walkingBounds = body
        panel.setFrameOrigin(CGPoint(x: area.midX - body.midX, y: upper.bounds.maxY + 30))
        panel.allowsWalking = true
        panel.isRoamingActive = true
        let now = ProcessInfo.processInfo.systemUptime
        func feet() -> CGFloat { panel.frame.minY + body.minY }
        func centre() -> CGFloat { panel.frame.minX + body.midX }
        var tick = 1
        while tick < 3_000, abs(feet() - upper.bounds.maxY) > 3 { panel.stepWalking(now: now + Double(tick) / 30); tick += 1 }
        var leftAt: CGFloat?, highest = -CGFloat.infinity, outward = true, previous = centre()
        while tick < 6_000 {
            panel.stepWalking(now: now + Double(tick) / 30); tick += 1
            if leftAt == nil, centre() < upper.bounds.minX || centre() > upper.bounds.maxX { leftAt = centre() }
            guard let start = leftAt else { previous = centre(); continue }
            highest = max(highest, feet())
            if (start > upper.bounds.midX) != (centre() >= previous) && centre() != previous { outward = false }
            previous = centre()
            if feet() < upper.bounds.maxY - 40 && abs(feet() - lower.bounds.maxY) <= 3 { break }
        }
        #expect(leftAt != nil)
        #expect(highest >= upper.bounds.maxY + 10) // Rose above the edge before coming down.
        #expect(outward)
        #expect(abs(feet() - lower.bounds.maxY - 2 / screen.backingScaleFactor) <= 2)
        let edge = leftAt.map { $0 > upper.bounds.midX ? upper.bounds.maxX : upper.bounds.minX } ?? 0
        #expect(abs(centre() - edge) >= body.width / 2) // Came down clear of the window it left.
    }

    @Test(arguments: [false, true])
    func roamingTurnsOrWalksOffTheWindowEdge(missesEdge: Bool) throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer {
            panel.allowsWalking = false
            panel.close()
        }
        let area = screen.visibleFrame
        let upper = WindowEdgeWalk.Target(id: 1, bounds: CGRect(x: area.midX - 110, y: area.minY + 200, width: 220, height: 80))
        // Wide enough below for the leap off the upper edge, which carries the pet about 85 pt outward from this height.
        let lower = WindowEdgeWalk.Target(id: 2, bounds: CGRect(x: area.midX - 410, y: area.minY + 50, width: 820, height: 80))
        let windows = [upper, lower]
        panel.walkingWindows = { _ in windows }
        panel.walkingWindowBounds = { id in windows.first { $0.id == id }?.bounds }
        panel.missesWindowEdge = { missesEdge }
        let body = CGRect(x: 12, y: 12, width: 80, height: 66)
        panel.walkingBounds = body
        panel.setFrameOrigin(CGPoint(x: area.midX - body.midX, y: upper.bounds.maxY + 30))
        panel.allowsWalking = true
        panel.isRoamingActive = true
        let now = ProcessInfo.processInfo.systemUptime
        for tick in 1...12 { panel.stepWalking(now: now + Double(tick) / 10) }
        #expect(abs(panel.frame.minY + body.minY - upper.bounds.maxY - 2 / screen.backingScaleFactor) <= 2)

        var fellFromEdge = false
        for tick in 13...60 {
            panel.stepWalking(now: now + Double(tick) / 10)
            if panel.frame.minY + body.minY < upper.bounds.maxY - 2, !fellFromEdge {
                fellFromEdge = true
                let centre = panel.frame.minX + body.midX
                #expect(centre < upper.bounds.minX || centre > upper.bounds.maxX)
            }
        }
        #expect(fellFromEdge == missesEdge)
        let landingHeight = missesEdge ? lower.bounds.maxY : upper.bounds.maxY
        #expect(abs(panel.frame.minY + body.minY - landingHeight - 2 / screen.backingScaleFactor) <= 2)
    }

    @Test func walkingFitsTheExposedLedgeAndTheRoomAboveIt() throws {
        let screen = CGRect(x: -300, y: 0, width: 300, height: 300)
        let window = CGRect(x: -280, y: 10, width: 360, height: 200)
        let target = WindowEdgeWalk.Target(id: 1, bounds: window)
        let foreground = WindowEdgeWalk.Target(id: 2, bounds: CGRect(x: -180, y: 150, width: 80, height: 100))
        let small = CGRect(x: 0, y: 8, width: 60, height: 60)
        let large = CGRect(x: 0, y: 8, width: 90, height: 100)
        let range = try #require(WindowEdgeWalk.support(target, in: [foreground][...], around: -40,
                                                       area: screen, body: small, topLimit: 240))
        #expect(range == -100 ... -60)
        #expect(WindowEdgeWalk.dropRange(bounds: window, supported: range, body: small, area: screen) == range)
        #expect(WindowEdgeWalk.support(target, in: [foreground][...], around: -140,
                                       area: screen, body: small, topLimit: 240) == nil)
        #expect(WindowEdgeWalk.support(target, in: [], around: -40,
                                       area: screen, body: large, topLimit: 240) == nil)
        var walk = WindowEdgeWalk(windowID: 1, x: 200)
        #expect(walk.advance(bounds: window, originRange: range, elapsed: 1) == -60)
        #expect(walk.advance(bounds: window, originRange: range, elapsed: 1) == -90)
    }

    @Test func lowStripsAreNotFootholds() {
        #expect(!WindowEdgeWalk.isFoothold(CGRect(x: 0, y: 32, width: 1512, height: 47))) // Invisible Chrome strip.
        #expect(!WindowEdgeWalk.isFoothold(CGRect(x: 0, y: 0, width: 400, height: 60)))
        #expect(WindowEdgeWalk.isFoothold(CGRect(x: 0, y: 0, width: 400, height: 80)))
    }

    @Test func dockShelfSizeFollowsTilesAndShrinksToFit() {
        // Measured with the accessibility API and a screenshot on 2026-11-27 (36 tiles, 2 separators):
        // bottom Dock tilesize 35 → 1372 pt; tilesize 19 → 786 pt wide, shelf top 43 pt above the screen's bottom;
        // left Dock tilesize 66 with too many tiles → shrank to 1019 pt.
        let large = DockFoothold.size(tileSize: 35, tiles: 36, separators: 2, maximum: 1512)
        #expect(abs(large.width - 1372) < 2)
        let small = DockFoothold.size(tileSize: 19, tiles: 36, separators: 2, maximum: 1512)
        #expect(abs(small.width - 786) < 2 && abs(small.height - 43) < 1)
        #expect(abs(DockFoothold.size(tileSize: 66, tiles: 36, separators: 2, maximum: 1019).width - 1019) < 0.5)
    }

    /// Report 2026-11-27: the Dock moved to the bottom while the pet walked the floor, and the pet kept walking
    /// behind it, out of reach of the mouse.
    @Test func aPetOnTheFloorUnderABottomDockClimbsOntoIt() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        panel.walkingWindows = { _ in [] }
        var dock: CGRect?
        panel.useDockShelf { _ in dock }
        panel.walkingBounds = CGRect(x: 30, y: 39, width: 28, height: 30)
        panel.isRoamingActive = true
        panel.setFrameOrigin(CGPoint(x: screen.frame.midX - 44, y: screen.frame.minY + 200))
        panel.allowsWalking = true
        let now = ProcessInfo.processInfo.systemUptime
        for step in 1...200 { panel.stepWalking(now: now + Double(step) / 30) } // Lands on the floor: no Dock yet.
        // On the floor: the walking gap (2 pt on a 1x display) plus the walking bob (up to 1.8 pt), not 200 pt up.
        #expect(panel.frame.minY <= screen.visibleFrame.minY + 2 / screen.backingScaleFactor + 2)
        let shelf = CGRect(x: screen.frame.midX - 300, y: screen.frame.minY, width: 600, height: 60)
        dock = shelf // The Dock appears at the bottom, around the pet.
        for step in 201...215 { panel.stepWalking(now: now + Double(step) / 30) }
        #expect(panel.frame.minY + 39 >= shelf.maxY) // The feet stand on the shelf, not behind it.
    }

    /// Report 2026-11-27: the pet walked the floor behind the Dock's end tile (Finder). Beside the Dock the body stays
    /// clear of it, and walking into its side climbs onto the shelf.
    @Test func aPetBesideABottomDockNeverWalksBehindItAndClimbsAtItsSide() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        let shelf = CGRect(x: screen.frame.minX + 400, y: screen.frame.minY, width: 600, height: 60)
        panel.walkingWindows = { _ in [] }
        panel.useDockShelf { _ in shelf }
        panel.walkingBounds = body
        panel.isRoamingActive = true
        panel.setFrameOrigin(CGPoint(x: shelf.minX - body.maxX - 20, y: screen.frame.minY)) // On the floor, left of it.
        panel.allowsWalking = true
        let now = ProcessInfo.processInfo.systemUptime
        var climbed = false
        // Random legs turn back within 120 pt of the side, so reaching it can take minutes of simulated time.
        for step in 1...30_000 {
            panel.stepWalking(now: now + Double(step) / 30)
            let sprite = body.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
            if sprite.minY < shelf.maxY { #expect(sprite.maxX <= shelf.minX + 0.5 || sprite.minX >= shelf.maxX - 0.5) }
            if sprite.minY >= shelf.maxY { climbed = true; break }
        }
        #expect(climbed)
    }

    /// 2026-11-27 request: a Dock made shorter is noticed, and a pet past its new end falls to the floor.
    @Test func aPetOnABottomDockFallsWhenTheDockShrinksUnderIt() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        var shelf = CGRect(x: screen.frame.midX - 400, y: screen.frame.minY, width: 800, height: 60)
        panel.walkingWindows = { _ in [] }
        panel.useDockShelf { _ in shelf }
        panel.missesWindowEdge = { false }
        panel.walkingBounds = body
        panel.isRoamingActive = true // Walking pets rescan; an idle pet waits for the screen-parameters change.
        panel.setFrameOrigin(CGPoint(x: shelf.minX + 20 - body.minX, y: shelf.maxY + 100)) // Above the Dock's left end.
        panel.allowsWalking = true
        let now = ProcessInfo.processInfo.systemUptime
        for step in 1...120 { panel.stepWalking(now: now + Double(step) / 30) }
        let restingFeet = shelf.maxY + 2 / screen.backingScaleFactor
        #expect(abs(panel.frame.minY + body.minY - restingFeet) <= 2) // Walking bob above the shelf.
        #expect(panel.frame.minX + body.maxX < shelf.minX + 200) // Still within what will be cut off (≤ 120 pt walked).
        shelf = shelf.insetBy(dx: 200, dy: 0) // The Dock gets shorter; the pet is now past its left end.
        for step in 121...300 {
            panel.stepWalking(now: now + Double(step) / 30)
            if panel.frame.minY + body.minY < shelf.maxY { break } // A later step can hop back onto the Dock.
        }
        #expect(panel.frame.minY + body.minY < shelf.maxY) // Fell beside it.
        let sprite = body.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
        #expect(sprite.maxX <= shelf.minX + 0.5)
    }

    /// Report 2026-12-14 (macOS 14): the pet view's first `onChange(initial:)` ran while the panel was being created,
    /// before the app stored it, so the walking bounds never arrived and an unlocked pet never fell.
    @Test func theContentSendsItsFirstValuesToThePanelBeingCreated() {
        _ = NSApplication.shared
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        let panel = FloatingPetPanel { panel in
            Color.clear.onChange(of: body, initial: true) { [weak panel] _, value in panel?.walkingBounds = value }
        }
        defer { panel.close() }
        panel.orderFrontRegardless()
        panel.contentView?.layoutSubtreeIfNeeded()
        #expect(panel.walkingBounds == body)
    }

    /// Report 2026-12-14 (Sonoma): shrinking the Dock left an idle (not roaming) unlocked pet floating at the old
    /// Dock height, since only walking pets rescan. The screen-parameters change makes it stand again.
    @Test func anIdlePetOnTheDockFallsOntoItWhenTheDockShrinks() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        var shelf = CGRect(x: screen.frame.midX - 300, y: screen.frame.minY, width: 600, height: 62)
        panel.walkingWindows = { _ in [] }
        panel.useDockShelf { _ in shelf }
        panel.walkingBounds = body
        panel.setFrameOrigin(CGPoint(x: shelf.midX - body.midX, y: shelf.maxY + 100))
        panel.allowsWalking = true // Not roaming: no AI activity.
        let now = ProcessInfo.processInfo.systemUptime
        func settle(from start: Int) { for step in start..<(start + 300) { panel.stepWalking(now: now + Double(step) / 30) } }
        func feet() -> CGFloat { panel.frame.minY + body.minY }
        settle(from: 1)
        #expect(abs(feet() - shelf.maxY) <= 3)

        shelf = CGRect(x: screen.frame.midX - 150, y: screen.frame.minY, width: 300, height: 32)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        settle(from: 400)
        #expect(abs(feet() - shelf.maxY) <= 3)
    }

    /// Report 2026-11-27: an idle pet dropped over the Dock's end tile (body partly past the end) fell behind the
    /// Dock and stayed there, because only walking pets climb from the floor.
    @Test func anIdlePetDroppedOverTheDocksEndStandsOnIt() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        let shelf = CGRect(x: screen.frame.midX - 300, y: screen.frame.minY, width: 600, height: 43)
        panel.walkingWindows = { _ in [] }
        panel.useDockShelf { _ in shelf }
        panel.walkingBounds = body
        panel.setFrameOrigin(CGPoint(x: shelf.minX - body.minX - 10, y: shelf.maxY + 200)) // Middle inside, edge out.
        panel.allowsWalking = true // Not roaming: no AI activity.
        let now = ProcessInfo.processInfo.systemUptime
        for step in 1...200 { panel.stepWalking(now: now + Double(step) / 30) }
        let sprite = body.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
        #expect(abs(sprite.minY - shelf.maxY) <= 2 && sprite.minX >= shelf.minX)
    }

    /// 2026-11-27 request: a pet behind the Dock could not be dragged. The pet now sits above the Dock.
    @Test func thePetSitsAboveTheDockAndBelowTheMenuBar() {
        let panel = FloatingPetPanel.forTesting()
        defer { panel.close() }
        #expect(panel.level.rawValue > Int(CGWindowLevelForKey(.dockWindow)))
        #expect(panel.level.rawValue < Int(CGWindowLevelForKey(.mainMenuWindow)))
    }

    @Test func aDockJumpArcsOverTheCornerFromStartToEnd() {
        let up = DockJump(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 32, y: 43), startTime: 0, landsOnDock: true)
        #expect(up.position(at: 0) == CGPoint(x: 0, y: 0))
        #expect(abs(up.position(at: up.total).x - 32) < 0.001 && abs(up.position(at: up.total).y - 43) < 0.001)
        let samples = stride(from: 0.0, through: up.total, by: up.total / 60).map { up.position(at: $0) }
        #expect(abs(samples.map(\.y).max()! - 61) < 0.5) // Peaks 18 pt above the Dock's top.
    }

    /// 2026-11-28 request: Dock jumps looked like 90°; they leave at 60°, up onto the Dock and down from it, and move
    /// sideways at an even speed in the air after crouching.
    @Test(arguments: [true, false])
    func aDockJumpTakesOffAtSixtyDegrees(up: Bool) {
        let (from, to): (CGFloat, CGFloat) = up ? (0, 43) : (43, 0)
        let run = DockJump.run(from: from, to: to)
        let jump = DockJump(start: CGPoint(x: 0, y: from), end: CGPoint(x: run, y: to), startTime: 0, landsOnDock: up)
        let dt = jump.duration / 1000
        let a = jump.position(at: DockJump.crouch), b = jump.position(at: DockJump.crouch + dt)
        #expect(abs(atan2(b.y - a.y, b.x - a.x) * 180 / .pi - 60) < 1)
        #expect(jump.position(at: DockJump.crouch * 0.9) == jump.start)
        #expect(jump.isFinished(at: jump.total) && !jump.isFinished(at: jump.total - 0.01))
        let xs = stride(from: DockJump.crouch, through: jump.total, by: jump.duration / 100).map { jump.position(at: $0).x }
        let speeds = zip(xs.dropFirst(), xs).map { $0 - $1 }
        #expect(speeds.allSatisfy { abs($0 - speeds[0]) < 0.01 })
    }

    @Test func aWalkingHopSpeedsUpAndSlowsDownSmoothly() {
        let samples = stride(from: 0.0, through: FloatingPetPanel.hopTotal, by: FloatingPetPanel.hopTotal / 200)
            .map(FloatingPetPanel.hopPace(at:))
        #expect(abs(samples.first! - 1) < 0.05 && abs(samples.last! - 1) < 0.05) // Walking speed at both ends.
        #expect(zip(samples.dropFirst(), samples).allSatisfy { abs($0 - $1) < 0.15 })
        #expect(samples.max()! > 3)
    }

    /// 2026-11-27 request: at the Dock's end the pet hops down instead of stopping, and hops back up from the floor.
    @Test func aRoamingPetHopsBetweenTheFloorAndABottomDock() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        let shelf = CGRect(x: screen.frame.midX - 150, y: screen.frame.minY, width: 300, height: 43)
        panel.walkingWindows = { _ in [] }
        panel.useDockShelf { _ in shelf }
        panel.walkingBounds = body
        panel.bottomContentInset = 39 // Feet at the window's floor line, as in the app with labels hidden.
        panel.isRoamingActive = true
        panel.setFrameOrigin(CGPoint(x: shelf.midX - body.midX, y: shelf.maxY + 100))
        panel.allowsWalking = true
        let now = ProcessInfo.processInfo.systemUptime
        var onShelf: Bool?, hopsUp = 0, hopsDown = 0, previous = panel.frame.origin
        for step in 1...30_000 {
            panel.stepWalking(now: now + Double(step) / 30)
            let sprite = body.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
            if sprite.minY < shelf.maxY - 0.5 { #expect(sprite.maxX <= shelf.minX + 0.5 || sprite.minX >= shelf.maxX - 0.5) }
            if step > 120 { #expect(hypot(panel.frame.minX - previous.x, panel.frame.minY - previous.y) <= 25) }
            previous = panel.frame.origin
            let standing = abs(sprite.minY - shelf.maxY) <= 3 ? true : sprite.minY <= screen.frame.minY + 3 ? false : nil
            if let standing, let was = onShelf, standing != was { if standing { hopsUp += 1 } else { hopsDown += 1 } }
            if let standing { onShelf = standing }
            if hopsUp > 0 && hopsDown > 0 { break }
        }
        #expect(hopsDown > 0 && hopsUp > 0)
    }

    /// 2026-11-28 request: the pet hops onto the Dock from the floor in the app, where it moves 0.5 pt a frame at
    /// 60 fps, the window origin snaps to whole points and the Dock's ends fall between points.
    @Test func aPetOnTheFloorHopsOntoTheDockAtAppFrameRate() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        let shelf = CGRect(x: screen.frame.midX - 393.3, y: screen.frame.minY, width: 786.4, height: 43)
        for startsLeft in [true, false] {
            let panel = FloatingPetPanel.forTesting()
            defer { panel.allowsWalking = false; panel.close() }
            panel.walkingWindows = { _ in [] }
            panel.useDockShelf { _ in shelf }
            panel.walkingBounds = body
            panel.bottomContentInset = 39
            panel.isRoamingActive = true
            // On the floor beside the Dock, 50 pt from its side.
            let x = startsLeft ? shelf.minX - body.maxX - 50 : shelf.maxX - body.minX + 50
            panel.setFrameOrigin(CGPoint(x: x, y: screen.frame.minY))
            panel.allowsWalking = true
            let now = ProcessInfo.processInfo.systemUptime
            var climbed = false
            for step in 1...(60 * 600) {
                panel.stepWalking(now: now + Double(step) / 60)
                if panel.frame.minY + body.minY >= shelf.maxY - 0.5, panel.frame.minY + body.minY <= shelf.maxY + 3,
                   (shelf.minX...shelf.maxX).contains(panel.frame.minX + body.midX) { climbed = true; break }
            }
            #expect(climbed, "starting \(startsLeft ? "left" : "right") of the Dock")
        }
    }
}

extension FloatingPetPanelTests {
    /// 2026-11-28 request: the pet takes off a little way short of the Dock instead of right against its side, lands
    /// a little way onto it, and hopping down lands a little way off the Dock too.
    @Test func dockJumpsKeepTheirDistanceFromTheDocksSide() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        let shelf = CGRect(x: screen.frame.midX - 150, y: screen.frame.minY, width: 300, height: 43)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        panel.walkingWindows = { _ in [] }
        panel.useDockShelf { _ in shelf }
        panel.isFullScreenSpace = { _, _ in false }
        panel.walkingBounds = body
        panel.bottomContentInset = 39
        panel.isRoamingActive = true
        var takeOffs: [CGRect] = [], endsAt: Int?, step = 0
        panel.onJump = { air in
            takeOffs.append(body.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY))
            endsAt = step + Int(((FloatingPetPanel.jumpCrouch + air) * 60).rounded(.up)) + 1
        }
        panel.setFrameOrigin(CGPoint(x: shelf.minX - body.maxX - 60, y: screen.frame.minY))
        panel.allowsWalking = true
        let now = ProcessInfo.processInfo.systemUptime
        var landings: [CGRect] = [], up = 0, down = 0
        while step < 60 * 900, up == 0 || down == 0 {
            step += 1
            panel.stepWalking(now: now + Double(step) / 60)
            guard let end = endsAt, step >= end, let start = takeOffs.last else { continue }
            endsAt = nil
            let sprite = body.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
            if abs(sprite.minY - start.minY) <= 3 { landings.append(sprite); continue } // A walking hop.
            landings.append(sprite)
            if sprite.minY > start.minY { up += 1 } else { down += 1 }
        }
        #expect(up > 0 && down > 0)
        for (start, end) in zip(takeOffs, landings) {
            let gap = FloatingPetPanel.dockJumpGap, inset = FloatingPetPanel.dockLandingInset
            if abs(end.minY - start.minY) <= 3 { continue }
            if end.minY > start.minY {
                // Up: from at least the gap beside the Dock to at least the inset onto it.
                #expect(start.maxX <= shelf.minX - gap + 1 || start.minX >= shelf.maxX + gap - 1)
                #expect(end.minX >= shelf.minX + inset - 1 && end.maxX <= shelf.maxX - inset + 1)
            } else {
                #expect(end.maxX <= shelf.minX - gap + 1 || end.minX >= shelf.maxX + gap - 1)
            }
        }
    }

    /// 2026-11-29 report: on a MacBook display with a camera housing a full-screen window starts below it, so it never
    /// covered the whole screen and the pet kept the hidden Dock's inset. Values measured on a 1512×982 built-in display
    /// below a 2048×1152 primary display (safe area top 32 pt).
    @Test func aFullScreenWindowBelowTheCameraHousingCountsAsFullScreen() {
        let builtIn = CGRect(x: 0, y: -982, width: 1512, height: 982)
        let fullScreen = CGRect(x: 0, y: 1185, width: 1512, height: 949)
        #expect(DockFoothold.coversScreen(fullScreen, screen: builtIn, primaryTop: 1152, cameraHousing: 32))
        // A zoomed window stops at the Dock; a screen without a housing still needs its whole height covered.
        #expect(!DockFoothold.coversScreen(CGRect(x: 0, y: 1185, width: 1512, height: 896), screen: builtIn, primaryTop: 1152,
                                           cameraHousing: 32))
        #expect(!DockFoothold.coversScreen(fullScreen, screen: builtIn, primaryTop: 1152, cameraHousing: 0))
        #expect(DockFoothold.coversScreen(CGRect(x: 0, y: 1152, width: 1512, height: 982), screen: builtIn, primaryTop: 1152,
                                          cameraHousing: 0))
    }

    /// 2026-11-28 report: in a full-screen app's Space the pet stood on a Dock that isn't there. A full-screen Space has
    /// no Dock, so the pet goes down to the screen's bottom; back in a Space with the Dock, it stands on the Dock again.
    @Test func switchingToAFullScreenSpaceDropsThePetOffTheDockAndBackOnIt() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        let shelf = CGRect(x: screen.frame.midX - 150, y: screen.frame.minY, width: 300, height: 43)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        var fullScreen = false
        panel.walkingWindows = { _ in [] }
        panel.useDockShelf { _ in shelf }
        panel.isFullScreenSpace = { _, _ in fullScreen }
        panel.walkingBounds = body
        panel.bottomContentInset = 39
        panel.setFrameOrigin(CGPoint(x: shelf.midX - body.midX, y: shelf.maxY + 100))
        panel.allowsWalking = true
        let now = ProcessInfo.processInfo.systemUptime
        func settle(from start: Int) { for step in start..<(start + 300) { panel.stepWalking(now: now + Double(step) / 30) } }
        func feet() -> CGFloat { panel.frame.minY + body.minY }
        settle(from: 1)
        #expect(abs(feet() - shelf.maxY) <= 3)

        fullScreen = true
        panel.standAgain()
        settle(from: 400)
        #expect(feet() <= screen.frame.minY + 3)

        fullScreen = false
        panel.standAgain()
        settle(from: 800)
        #expect(abs(feet() - shelf.maxY) <= 3)
    }
}

extension FloatingPetPanelTests {
    /// 2026-11-28 request: while walking the pet sometimes hops, like the Dock hop, carried forward along an arc.
    @Test func aWalkingPetHopsForwardAlongTheDockHopsArc() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel.forTesting()
        defer { panel.allowsWalking = false; panel.close() }
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        panel.walkingWindows = { _ in [] }
        panel.useDockShelf { _ in nil }
        panel.hopInterval = { 1 }
        panel.walkingBounds = body
        panel.bottomContentInset = 39
        panel.isRoamingActive = true
        panel.setFrameOrigin(CGPoint(x: screen.visibleFrame.midX - body.midX, y: screen.visibleFrame.minY))
        panel.allowsWalking = true
        let now = ProcessInfo.processInfo.systemUptime
        // Land on the floor first.
        for step in 1...60 { panel.stepWalking(now: now + Double(step) / 60) }
        let floor = panel.frame.minY
        var hops: [(peak: CGFloat, span: CGFloat)] = [], airborne: (start: CGFloat, peak: CGFloat)?
        for step in 61...(60 * 30) {
            panel.stepWalking(now: now + Double(step) / 60)
            let lift = panel.frame.minY - floor
            if lift > 3 {
                airborne = (airborne?.start ?? panel.frame.minX, max(airborne?.peak ?? 0, lift))
            } else if let jump = airborne {
                hops.append((jump.peak, abs(panel.frame.minX - jump.start)))
                airborne = nil
            }
        }
        #expect(hops.count >= 5)
        for hop in hops {
            #expect(hop.peak > 26 && hop.peak < 30.5) // 28 pt, plus the walking bob.
            #expect(hop.span > 25) // Forward along the arc, not in place.
        }
    }
}

extension FloatingPetPanel {
    /// Tests describe their own screen: a full-screen app on the machine running them must not take the Dock away.
    static func forTesting() -> FloatingPetPanel {
        let panel = FloatingPetPanel { _ in Color.clear }
        panel.isFullScreenSpace = { _, _ in false }
        return panel
    }
}

private extension FloatingPetPanel {
    func useDockShelf(_ shelf: @escaping (NSScreen) -> CGRect?) {
        dockShelf = shelf
        hasBottomDock = { shelf($0) != nil }
    }
}
