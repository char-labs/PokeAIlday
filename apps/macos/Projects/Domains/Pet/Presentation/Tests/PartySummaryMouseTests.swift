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

    @Test func clickingAnotherPokemonStillSwitchesToIt() throws {
        var selected: [UUID] = []
        let (window, _) = host(summary(.condition) { selected.append($0) })
        defer { window.close() }
        try click(slot: 1, in: window)
        #expect(selected == [party[1].id])
    }
}
