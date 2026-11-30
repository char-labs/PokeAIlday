import AppKit
import SwiftUI
import Testing
@testable import PetPresentation

struct HGSSPartyContextMenuTests {
    @Test func leadEntryAppearsOnlyForAHealthyNonLeadOutsideBattle() {
        typealias Menu = HGSSPartyContextMenu
        #expect(Menu.options(inBattle: false, isLocalOnly: true, canLead: true) == [.summary, .lead, .item, .swap, .nickname, .quit])
        // The current lead or a fainted Pokémon: no lead entry.
        #expect(Menu.options(inBattle: false, isLocalOnly: true, canLead: false) == [.summary, .item, .swap, .nickname, .quit])
        #expect(Menu.options(inBattle: false, isLocalOnly: false, canLead: true) == [.summary, .lead, .swap, .quit])
        #expect(Menu.options(inBattle: true, isLocalOnly: true, canLead: true) == [.summary, .quit])
    }
}

@MainActor
struct HGSSPartyContextMenuLayoutTests {
    @Test func theLongestMenuFitsAboveThePromptBar() {
        let options = HGSSPartyContextMenu.options(inBattle: false, isLocalOnly: true, canLead: true)
        let host = NSHostingView(rootView: HGSSPartyContextMenu(options: options, selectedIndex: 0) { _ in }.padding(HGSS.Metrics.gap))
        #expect(host.fittingSize.height <= 328)
    }
}

@MainActor
@Suite(.serialized)
struct PartyModalInteractionTests {
    @Test func repeatedClicksAndShortcutsReachOnlyTheForegroundPanel() throws {
        var background = 0, foreground = 0
        func scene(presented: Bool) -> some View {
            Button { background += 1 } label: {
                Color.green.frame(width: 240, height: 80)
            }
            .buttonStyle(.plain)
            .gameKeyboard(priority: 100) { _ in background += 1; return true }
            .panelModal(isPresented: presented) {
                Button { foreground += 1 } label: { Color.blue.frame(width: 60, height: 60) }
                    .buttonStyle(.plain)
                    .gameKeyboard { _ in foreground += 1; return true }
            }
        }
        let host = NSHostingView(rootView: scene(presented: true))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        func settle() {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        func click(_ x: CGFloat) throws {
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 40), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
            }
        }
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
        settle()
        try click(20); try click(20); try click(120)
        #expect(GameKeyboardRouter.shared.route(key, in: window))
        #expect(background == 0 && foreground == 2)
        host.rootView = scene(presented: false)
        settle()
        try click(20)
        #expect(GameKeyboardRouter.shared.route(key, in: window))
        #expect(background == 2 && foreground == 2)
    }
}
