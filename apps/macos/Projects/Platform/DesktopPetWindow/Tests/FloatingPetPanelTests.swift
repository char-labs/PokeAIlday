import AppKit
@testable import DesktopPetWindow
import SwiftUI
import Testing

@MainActor
struct FloatingPetPanelTests {
    @Test func shownPetCanOverlapTheMenuBarWithinItsTopLimit() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel(content: Color.clear)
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
        let panel = FloatingPetPanel(content: Color.clear)
        defer { panel.allowsWalking = false; panel.close() }
        panel.walkingWindows = { [] }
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

    @Test func dragKeepsMouseDownAnchorThroughReversalsAndRelease() throws {
        _ = NSApplication.shared
        let panel = FloatingPetPanel(content: Color.clear)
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
        let panel = FloatingPetPanel(content: Color.clear)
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
        panel.walkingWindows = { fullScans += 1; return windows }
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
        let panel = FloatingPetPanel(content: Color.clear)
        defer {
            panel.allowsWalking = false
            panel.close()
        }
        let area = screen.visibleFrame
        let x = area.midX
        let y = area.minY + 80
        let narrow = WindowEdgeWalk.Target(id: 1, bounds: CGRect(x: x - 40, y: y + 80, width: 80, height: 100))
        let lower = WindowEdgeWalk.Target(id: 2, bounds: CGRect(x: x - 200, y: y, width: 400, height: 80))
        panel.walkingWindows = { [narrow, lower] }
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

    @Test(arguments: [false, true])
    func roamingTurnsOrWalksOffTheWindowEdge(missesEdge: Bool) throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel(content: Color.clear)
        defer {
            panel.allowsWalking = false
            panel.close()
        }
        let area = screen.visibleFrame
        let upper = WindowEdgeWalk.Target(id: 1, bounds: CGRect(x: area.midX - 110, y: area.minY + 200, width: 220, height: 80))
        let lower = WindowEdgeWalk.Target(id: 2, bounds: CGRect(x: area.midX - 210, y: area.minY + 50, width: 420, height: 80))
        let windows = [upper, lower]
        panel.walkingWindows = { windows }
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

    @Test func dockShelfWidthFollowsTilesAndShrinksToFit() {
        // Measured with the accessibility API: 36 tiles and 2 separators shrank to 27.3 pt tiles on a 1019 pt shelf.
        #expect(abs(DockFoothold.width(tileSize: 66, tiles: 36, separators: 2, maximum: 1019) - 1019) < 0.5)
        #expect(abs(DockFoothold.width(tileSize: 27.3, tiles: 36, separators: 2, maximum: 2000) - 1019) < 2)
        #expect(abs(DockFoothold.width(tileSize: 48, tiles: 10, separators: 1, maximum: 2000) - 48 * 10.87) < 0.01)
    }
}
