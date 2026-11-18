import AppKit
import DesktopPetWindow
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
}
