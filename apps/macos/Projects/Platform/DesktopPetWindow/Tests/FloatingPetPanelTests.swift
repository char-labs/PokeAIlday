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
        panel.dockShelf = { _ in nil } // Independent of where this Mac's Dock is.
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
        panel.dockShelf = { _ in nil }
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
        let panel = FloatingPetPanel(content: Color.clear)
        defer { panel.allowsWalking = false; panel.close() }
        panel.walkingWindows = { [] }
        var dock: CGRect?
        panel.dockShelf = { _ in dock }
        panel.walkingBounds = CGRect(x: 30, y: 39, width: 28, height: 30)
        panel.isRoamingActive = true
        panel.setFrameOrigin(CGPoint(x: screen.frame.midX - 44, y: screen.frame.minY + 200))
        panel.allowsWalking = true
        let now = ProcessInfo.processInfo.systemUptime
        for step in 1...200 { panel.stepWalking(now: now + Double(step) / 30) } // Lands on the floor: no Dock yet.
        #expect(panel.frame.minY <= screen.visibleFrame.minY + 2) // On the floor.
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
        let panel = FloatingPetPanel(content: Color.clear)
        defer { panel.allowsWalking = false; panel.close() }
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        let shelf = CGRect(x: screen.frame.minX + 400, y: screen.frame.minY, width: 600, height: 60)
        panel.walkingWindows = { [] }
        panel.dockShelf = { _ in shelf }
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
        let panel = FloatingPetPanel(content: Color.clear)
        defer { panel.allowsWalking = false; panel.close() }
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        var shelf = CGRect(x: screen.frame.midX - 400, y: screen.frame.minY, width: 800, height: 60)
        panel.walkingWindows = { [] }
        panel.dockShelf = { _ in shelf }
        panel.missesWindowEdge = { false }
        panel.walkingBounds = body
        panel.isRoamingActive = true // Walking pets rescan; an idle pet stays put, as on a window.
        panel.setFrameOrigin(CGPoint(x: shelf.minX + 20 - body.minX, y: shelf.maxY + 100)) // Above the Dock's left end.
        panel.allowsWalking = true
        let now = ProcessInfo.processInfo.systemUptime
        for step in 1...120 { panel.stepWalking(now: now + Double(step) / 30) }
        #expect(abs(panel.frame.minY + body.minY - shelf.maxY) <= 2) // Standing on the Dock.
        #expect(panel.frame.minX + body.maxX < shelf.minX + 200) // Still within what will be cut off (≤ 120 pt walked).
        shelf = shelf.insetBy(dx: 200, dy: 0) // The Dock gets shorter; the pet is now past its left end.
        for step in 121...300 { panel.stepWalking(now: now + Double(step) / 30) }
        #expect(panel.frame.minY + body.minY < shelf.maxY) // Fell beside it.
        let sprite = body.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
        #expect(sprite.maxX <= shelf.minX + 0.5)
    }

    /// Report 2026-11-27: an idle pet dropped over the Dock's end tile (body partly past the end) fell behind the
    /// Dock and stayed there, because only walking pets climb from the floor.
    @Test func anIdlePetDroppedOverTheDocksEndStandsOnIt() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel(content: Color.clear)
        defer { panel.allowsWalking = false; panel.close() }
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        let shelf = CGRect(x: screen.frame.midX - 300, y: screen.frame.minY, width: 600, height: 43)
        panel.walkingWindows = { [] }
        panel.dockShelf = { _ in shelf }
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
        let panel = FloatingPetPanel(content: Color.clear)
        defer { panel.close() }
        #expect(panel.level.rawValue > Int(CGWindowLevelForKey(.dockWindow)))
        #expect(panel.level.rawValue < Int(CGWindowLevelForKey(.mainMenuWindow)))
    }

    @Test func aDockJumpArcsOverTheCornerFromStartToEnd() {
        let up = DockJump(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 32, y: 43), startTime: 0, landsOnDock: true)
        #expect(up.position(at: 0) == CGPoint(x: 0, y: 0))
        #expect(abs(up.position(at: up.duration).x - 32) < 0.001 && abs(up.position(at: up.duration).y - 43) < 0.001)
        let samples = stride(from: 0.0, through: up.duration, by: up.duration / 60).map { up.position(at: $0) }
        #expect(abs(samples.map(\.y).max()! - 61) < 0.5) // Peaks 18 pt above the Dock's top.
        #expect(samples.allSatisfy { $0.y >= 43 - 0.001 || $0.x == 0 }) // No sideways move below the Dock's top.
        let down = DockJump(start: CGPoint(x: 0, y: 43), end: CGPoint(x: -32, y: 0), startTime: 0, landsOnDock: false)
        let fall = stride(from: 0.0, through: down.duration, by: down.duration / 60).map { down.position(at: $0) }
        #expect(fall.allSatisfy { $0.y >= 43 - 0.001 || abs($0.x + 32) < 0.001 }) // Crosses before dropping.
    }

    /// 2026-11-27 request: at the Dock's end the pet hops down instead of stopping, and hops back up from the floor.
    @Test func aRoamingPetHopsBetweenTheFloorAndABottomDock() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let panel = FloatingPetPanel(content: Color.clear)
        defer { panel.allowsWalking = false; panel.close() }
        let body = CGRect(x: 30, y: 39, width: 28, height: 30)
        let shelf = CGRect(x: screen.frame.midX - 150, y: screen.frame.minY, width: 300, height: 43)
        panel.walkingWindows = { [] }
        panel.dockShelf = { _ in shelf }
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
}
