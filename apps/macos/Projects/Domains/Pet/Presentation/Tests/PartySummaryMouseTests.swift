import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// Spec 2026-12-08-summary-stats-by-mouse: the stats page (the original top screen) had no mouse entry.
@MainActor
struct PartySummaryMouseTests {
    private final class Anchor {}
    private var bundle: Bundle { Bundle(for: Anchor.self) }
    private let party = [GamePokemon(species: "Alakazam", level: 28), GamePokemon(species: "Gengar", level: 30)]

    private func summary(_ page: PartyPokemonSummaryView.SummaryPage, onSelect: @escaping (UUID) -> Void = { _ in }) -> some View {
        PartyPokemonSummaryView(pokemon: party[0], sprite: nil, isActive: true, onBack: {}, onHeal: {}, onChooseActive: {},
            canChooseActive: true, party: party,
            menuIcon: { _ in NSImage(size: NSSize(width: 64, height: 64)) }, onSelectPokemon: onSelect, page: page)
            .environment(\.hgssAssetBundle, bundle)
    }

    private func pixels(_ host: NSView) throws -> Data {
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return try #require(bitmap.tiffRepresentation)
    }

    private func host(_ view: some View) -> (NSWindow, NSHostingView<AnyView>) {
        let host = NSHostingView(rootView: AnyView(view))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: HGSS.Metrics.canvas), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return (window, host)
    }

    /// Clicks the middle of a party slot; slots are top-left canvas rects, window points start at the bottom left.
    private func click(slot index: Int, in window: NSWindow) throws {
        let slot = PartyPokemonSummaryView.partySlot(index)
        let point = NSPoint(x: slot.midX, y: HGSS.Metrics.canvas.height - slot.midY)
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    @Test(arguments: [PartyPokemonSummaryView.SummaryPage.condition, .moves])
    func clickingTheShownPokemonAgainOpensItsStatsPage(from page: PartyPokemonSummaryView.SummaryPage) throws {
        var selected: [UUID] = []
        let (window, host) = host(summary(page) { selected.append($0) })
        defer { window.close() }
        try click(slot: 0, in: window)
        let (expectedWindow, expected) = self.host(summary(.stats))
        defer { expectedWindow.close() }
        #expect(try pixels(host) == pixels(expected))
        #expect(selected.isEmpty)
    }

    /// The battle party's summary had empty slots and no way to another Pokémon (user report 2026-12-22).
    @Test func theBattleSummaryWalksThePartyByKeyAndByMouse() throws {
        final class Shown { var ids: [UUID] = [] }
        struct Battle: View {
            let party: [GamePokemon], shown: Shown
            @State var index = 0
            var body: some View {
                HGSSBattleSelectPokemonPanel(pokemon: party[index], activeID: party[0].id, icon: EmptyView(), summarySprite: nil,
                    party: party, menuIcon: { _ in NSImage(size: NSSize(width: 64, height: 64)) },
                    onSelectPokemon: { id in shown.ids.append(id); index = party.firstIndex { $0.id == id } ?? 0 },
                    onShift: {}, onHeal: {}, onBack: {})
            }
        }
        let shown = Shown()
        let (window, _) = host(Battle(party: party, shown: shown).environment(\.hgssAssetBundle, bundle))
        defer { window.close() }
        func press(_ code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        try press(125) // 능력치를 본다
        try press(36)
        try press(125) // The next Pokémon, still on the stats page.
        #expect(shown.ids == [party[1].id])
        try press(126)
        #expect(shown.ids == [party[1].id, party[0].id])
        try press(124) // 싸울 기술: the slots are filled and can be clicked.
        try click(slot: 1, in: window)
        #expect(shown.ids == [party[1].id, party[0].id, party[1].id])
    }

    @Test func clickingAnotherPokemonStillSwitchesToIt() throws {
        var selected: [UUID] = []
        let (window, _) = host(summary(.condition) { selected.append($0) })
        defer { window.close() }
        try click(slot: 1, in: window)
        #expect(selected == [party[1].id])
    }
}
