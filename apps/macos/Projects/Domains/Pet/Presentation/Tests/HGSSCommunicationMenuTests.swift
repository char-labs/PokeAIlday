import AppKit
import SwiftUI
import Testing
@testable import PetPresentation

@MainActor
struct HGSSCommunicationMenuTests {
    private func open(trade: @escaping () -> Void = {}, battle: @escaping () -> Void = {}, back: @escaping () -> Void = {})
        -> (NSWindow, (UInt16) throws -> Void) {
        let host = NSHostingView(rootView: HGSSCommunicationMenu(onTrade: trade, onBattle: battle, onBack: back))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        return (window, { code in
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        })
    }

    @Test func enterOpensTheTradeFirst() throws {
        var log: [String] = []
        let (window, press) = open(trade: { log.append("trade") }, battle: { log.append("battle") })
        defer { window.close() }
        try press(36)
        #expect(log == ["trade"])
    }

    @Test func downThenEnterOpensBattle() throws {
        var log: [String] = []
        let (window, press) = open(trade: { log.append("trade") }, battle: { log.append("battle") })
        defer { window.close() }
        try press(125)
        try press(36)
        #expect(log == ["battle"])
    }

    @Test func escReturnsToTheMenu() throws {
        var backs = 0
        let (window, press) = open(back: { backs += 1 })
        defer { window.close() }
        try press(53)
        #expect(backs == 1)
    }

    @Test func anActiveTradeSkipsTheChooser() {
        #expect(CommunicationMode.resolved(.menu, tradeInProgress: true) == .trade)
        #expect(CommunicationMode.resolved(.menu, tradeInProgress: false) == .menu)
        #expect(CommunicationMode.resolved(.battle, tradeInProgress: false) == .battle)
    }

    @Test func anActiveBattleSkipsTheChooser() {
        #expect(CommunicationMode.resolved(.menu, tradeInProgress: false, battleInProgress: true) == .battle)
        // A notification sets the mode itself, so a trade one is not drawn as the battle screen.
        #expect(CommunicationMode.resolved(.trade, tradeInProgress: false, battleInProgress: true) == .trade)
    }
}
