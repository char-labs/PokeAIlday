import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class LinkBattleEntryResources: NSObject {}

/// Choosing nearby battle entries on the HGSS party screen in its ENTER context
/// (party_menu.c `sub_0207B23C`, party_menu_list_items.c `PartyMonContextMenuAction_Enter`/`_NoEntry`).
@MainActor
struct HGSSLinkBattleEntryScreenTests {
    private static let party = ["Bulbasaur", "Pikachu", "Geodude", "Magikarp", "Mankey", "Zubat"].map { GamePokemon(species: $0, level: 20) }

    private func host(_ party: [GamePokemon], size: LinkBattleSize, rule: LinkBattleRule = .single, waiting: Bool = false,
                      entries: [Int]? = nil, message: String? = nil, cursor: Int = 0, summaryOpen: Bool = false,
                      onConfirm: @escaping ([GamePokemon]) -> Void = { _ in }, onCancel: @escaping () -> Void = {}) throws -> (NSWindow, NSHostingView<AnyView>) {
        let bundle = Bundle(for: LinkBattleEntryResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let view = HGSSLinkBattleEntryScreen(party: party, size: size, rule: rule, waiting: waiting, onConfirm: onConfirm, onCancel: onCancel,
                                             entries: entries, message: message, cursor: cursor, summaryOpen: summaryOpen)
            .environment(\.colorScheme, .light).environment(\.hgssAssetBundle, bundle)
        let host = NSHostingView(rootView: AnyView(view))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return (window, host)
    }

    private func press(_ keys: UInt16..., in window: NSWindow) throws {
        for keyCode in keys {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
            #expect(GameKeyboardRouter.shared.route(event, in: window))
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        }
    }

    private func screen(_ host: NSHostingView<AnyView>) throws -> Data {
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return try #require(bitmap.cgImage?.dataProvider?.data as Data?)
    }

    /// The bottom strip (prompt bar or message window), y 288–384.
    private func bottom(_ host: NSHostingView<AnyView>) throws -> Data {
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let image = try #require(bitmap.cgImage)
        let scale = CGFloat(image.height) / host.bounds.height
        let strip = try #require(image.cropping(to: CGRect(x: 0, y: 288 * scale, width: CGFloat(image.width), height: 96 * scale)))
        return try #require(strip.dataProvider?.data as Data?)
    }

    private let enter: UInt16 = 36, esc: UInt16 = 53, up: UInt16 = 126, down: UInt16 = 125, left: UInt16 = 123, right: UInt16 = 124

    @Test func enterAddsInOrderAndNoEntryRemoves() throws {
        let party = Array(Self.party.prefix(4))
        var confirmed: [[UUID]] = []
        let (window, _) = try host(party, size: .free, onConfirm: { confirmed.append($0.map(\.id)) })
        defer { window.close() }
        try press(enter, enter, in: window) // Card 1 → ENTER.
        try press(right, right, enter, enter, in: window) // Card 3 → ENTER.
        try press(down, enter, in: window) // Card 3 has nothing below: CONFIRM.
        #expect(confirmed == [[party[0].id, party[2].id]])
        try press(up, left, left, left, enter, enter, in: window) // Back to card 1 → NO ENTRY.
        try press(down, down, enter, in: window)
        #expect(confirmed.last == [party[2].id])
    }

    @Test func confirmIsDisabledUntilTheSizeIsMet() throws {
        var confirmed = 0
        let (window, host) = try host(Array(Self.party.prefix(4)), size: .three, onConfirm: { _ in confirmed += 1 })
        defer { window.close() }
        try press(enter, enter, right, enter, enter, in: window) // Two of three.
        try press(down, down, enter, in: window) // CONFIRM.
        #expect(confirmed == 0)
        // The original says why (msg_0300 108).
        let (expectedWindow, expected) = try self.host(Array(Self.party.prefix(4)), size: .three, entries: [0, 1],
                                                       message: LinkBattleCenter.partyNeeded(.three))
        defer { expectedWindow.close() }
        #expect(try bottom(host) == bottom(expected))
    }

    @Test func aFourthEntryInThreeShowsTheOriginalLimit() throws {
        var confirmed: [[UUID]] = []
        let party = Array(Self.party.prefix(4))
        let (window, host) = try host(party, size: .three, onConfirm: { confirmed.append($0.map(\.id)) })
        defer { window.close() }
        try press(enter, enter, right, enter, enter, right, enter, enter, in: window)
        // The third entry fills the size and the cursor jumps to CONFIRM, as HGSS does; ↑ reaches card 4.
        try press(up, enter, enter, in: window)
        let (expectedWindow, expected) = try self.host(party, size: .three, entries: [0, 1, 2],
                                                       message: HGSSLinkBattleEntryScreen.tooMany)
        defer { expectedWindow.close() }
        #expect(try bottom(host) == bottom(expected))
        try press(enter, in: window) // Closes the message; the three stay entered.
        try press(down, enter, in: window)
        #expect(confirmed == [party.prefix(3).map(\.id)])
    }

    @Test func sixWithExactlySixStartsFull() throws {
        var confirmed: [[UUID]] = []
        let party = Self.party
        let (window, _) = try host(party, size: .six, onConfirm: { confirmed.append($0.map(\.id)) })
        defer { window.close() }
        try press(down, down, down, enter, in: window) // Every card is already entered.
        #expect(confirmed == [party.map(\.id)])
        // Only the order changes: NO ENTRY then ENTER moves card 1 to SIXTH.
        try press(up, left, left, left, left, left, enter, enter, enter, enter, in: window)
        try press(down, down, down, enter, in: window)
        #expect(confirmed.last == (party.dropFirst() + [party[0]]).map(\.id))
    }

    @Test func waitingShowsAwaitingYourFriend() throws {
        var confirmed = 0, cancelled = 0
        let party = Array(Self.party.prefix(3))
        let (window, host) = try host(party, size: .three, waiting: true, entries: [0, 1, 2],
                                      onConfirm: { _ in confirmed += 1 }, onCancel: { cancelled += 1 })
        defer { window.close() }
        let (choosingWindow, choosing) = try self.host(party, size: .three, entries: [0, 1, 2])
        defer { choosingWindow.close() }
        #expect(try bottom(host) != bottom(choosing))
        try press(enter, in: window) // Enter does nothing once confirmed: it must not leave the battle.
        #expect(confirmed == 0 && cancelled == 0)
        try press(esc, in: window) // Only Esc leaves.
        #expect(cancelled == 1)
    }

    @Test func summaryOpensFromTheMenuAndEscReturnsToTheParty() throws {
        var cancelled = 0
        let party = Array(Self.party.prefix(3))
        let (window, host) = try host(party, size: .three, onCancel: { cancelled += 1 })
        defer { window.close() }
        let (summaryWindow, summary) = try self.host(party, size: .three, summaryOpen: true)
        defer { summaryWindow.close() }
        let (gridWindow, grid) = try self.host(party, size: .three)
        defer { gridWindow.close() }
        try press(enter, down, enter, in: window) // Card 1 → SUMMARY (ENTER, SUMMARY, QUIT).
        #expect(try screen(host) == screen(summary))
        try press(esc, in: window)
        #expect(cancelled == 0)
        #expect(try screen(host) == screen(grid))
    }

    private func region(_ host: NSHostingView<AnyView>, _ rect: CGRect) throws -> Data {
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let image = try #require(bitmap.cgImage)
        let scale = CGFloat(image.height) / host.bounds.height
        let crop = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
        return try #require(image.cropping(to: crop)?.dataProvider?.data as Data?)
    }

    private func summaryHost(_ pokemon: GamePokemon, showsHeal: Bool) throws -> (NSWindow, NSHostingView<AnyView>) {
        let view = PartyPokemonSummaryView(pokemon: pokemon, sprite: nil, isActive: false, onBack: {}, onHeal: {},
                                           onChooseActive: {}, canChooseActive: false, showsHeal: showsHeal)
            .environment(\.colorScheme, .light).environment(\.hgssAssetBundle, Bundle(for: LinkBattleEntryResources.self))
        let host = NSHostingView(rootView: AnyView(view))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return (window, host)
    }

    /// The healed copies cannot be healed: the summary leaves its heal button out here, and lists the party on the right.
    @Test func summaryHasNoHealButtonAndWalksTheParty() throws {
        let party = Array(Self.party.prefix(3))
        let (window, host) = try host(party, size: .three, summaryOpen: true)
        defer { window.close() }
        let (withoutWindow, without) = try summaryHost(party[0], showsHeal: false)
        defer { withoutWindow.close() }
        let (withWindow, with) = try summaryHost(party[0], showsHeal: true)
        defer { withWindow.close() }
        // The heal button (`PartyPokemonSummaryView.heal`), in image coordinates.
        let heal = CGRect(x: 320, y: 288, width: 80, height: 36)
        #expect(try region(without, heal) != region(with, heal))
        #expect(try region(host, heal) == region(without, heal))
        // ↓ on the info page walks the party, as on the party screen's summary.
        let (secondWindow, second) = try self.host(party, size: .three, cursor: 1, summaryOpen: true)
        defer { secondWindow.close() }
        #expect(try screen(host) != screen(second))
        try press(down, in: window)
        #expect(try screen(host) == screen(second))
    }

    @Test func flatConfirmSendsTheSavedPokemonNotTheBattleCopy() throws {
        var pet = GamePokemon(species: "Charizard", level: 88)
        pet.hp = 10
        var confirmed: [GamePokemon] = []
        let (window, _) = try host([pet], size: .free, rule: .flat, onConfirm: { confirmed = $0 })
        defer { window.close() }
        try press(enter, enter, in: window) // ENTER; the only place in Free is not full, so the cursor stays.
        try press(down, enter, in: window)
        #expect(confirmed.count == 1)
        #expect(confirmed.first?.progression.profile.level == 88)
        #expect(confirmed.first?.hp == 10)
        #expect(confirmed.first?.id == pet.id)
    }

    @Test func escClosesTheMenuThenLeaves() throws {
        var cancelled = 0
        let (window, _) = try host(Array(Self.party.prefix(3)), size: .three, onCancel: { cancelled += 1 })
        defer { window.close() }
        try press(enter, esc, in: window)
        #expect(cancelled == 0)
        try press(esc, in: window)
        #expect(cancelled == 1)
    }
}
