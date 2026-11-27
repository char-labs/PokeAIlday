import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class MoveRelearnerResources: NSObject {}

/// Heart Scale move relearner (spec 2026-11-26): keyboard path through the party, the move list
/// and the shared HGSS forget flow.
@MainActor
struct MoveRelearnerPanelTests {
    private let tackle = GameMove(name: "Tackle", power: 35, pp: 35, maxPP: 35, moveId: 33, type: "normal", damageClass: "physical")

    private func host(_ party: [GamePokemon], relearnable: @escaping (UUID) -> [GameMove],
                      onBack: @escaping () -> Void = {}, onRelearn: @escaping (Int, UUID, Int) -> Bool)
        throws -> (NSWindow, NSHostingView<AnyView>) {
        let bundle = Bundle(for: MoveRelearnerResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let view = MoveRelearnerPanel(party: party, scales: 2, relearnable: relearnable, icon: { _ in AnyView(Color.clear) },
                                      portrait: { _ in AnyView(Color.green.opacity(0.4)) }, onBack: onBack, onRelearn: onRelearn)
            .environment(\.colorScheme, .light).environment(\.hgssAssetBundle, bundle)
        let host = NSHostingView(rootView: AnyView(view))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 768), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return (window, host)
    }

    private func press(_ keyCode: UInt16, in window: NSWindow) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
        #expect(GameKeyboardRouter.shared.route(event, in: window))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    @Test func fourMovesRememberThroughTheForgetFlow() throws {
        let pet = try HGSSBattleFixture.pokemon("Bulbasaur", level: 20, moves: ["Poison Powder", "Sleep Powder", "Take Down", "Razor Leaf"])
        var taught: [(Int, UUID, Int)] = []
        var backs = 0
        let (window, host) = try host([pet], relearnable: { [tackle] _ in [tackle] }, onBack: { backs += 1 }) { taught.append(($0, $1, $2)); return true }
        defer { window.close() }
        try press(36, in: window) // Party: Bulbasaur.
        try press(36, in: window) // Move list: Tackle.
        try press(36, in: window) // "wants to learn" → four moves.
        try press(36, in: window) // → "forget another move?"
        try press(126, in: window); try press(36, in: window) // YES → replacement list.
        try press(36, in: window) // Slot 0.
        try press(126, in: window); try press(36, in: window) // YES, forget it.
        #expect(taught.count == 1)
        #expect(taught.first.map { $0.0 == 33 && $0.1 == pet.id && $0.2 == 0 } == true)
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent("move-relearner-done.png"))
        // The panel shows the receipt pages itself, one box at a time: "1, 2, ... Poof!", forgot, "And...", learned.
        for _ in 0..<3 { try press(36, in: window) }
        #expect(backs == 0)
        try press(36, in: window)
        #expect(backs == 1)
    }

    @Test func listScreenRendersTheMoveDetails() throws {
        let pet = try HGSSBattleFixture.pokemon("Bulbasaur", level: 20, moves: ["Vine Whip"])
        let (window, host) = try host([pet], relearnable: { [tackle] _ in [tackle] }) { _, _, _ in false }
        defer { window.close() }
        try press(36, in: window)
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent("move-relearner-list.png"))
    }

    private func save(_ host: NSHostingView<AnyView>, _ name: String) throws {
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent(name))
    }

    /// Both DS screens: party cards with the count of moves to remember, then a list longer than one page.
    @Test func bothScreensShowThePartyAndAScrollingMoveList() throws {
        let bulbasaur = try HGSSBattleFixture.pokemon("Bulbasaur", level: 20, moves: ["Vine Whip", "Growl"])
        let pikachu = try HGSSBattleFixture.pokemon("Pikachu", level: 12, moves: ["Thunder Shock"])
        let list = [tackle,
            GameMove(name: "Leech Seed", power: 0, pp: 10, maxPP: 10, moveId: 73, type: "grass", damageClass: "status"),
            GameMove(name: "Poison Powder", power: 0, pp: 35, maxPP: 35, moveId: 77, type: "poison", damageClass: "status"),
            GameMove(name: "Sleep Powder", power: 0, pp: 15, maxPP: 15, moveId: 79, type: "grass", damageClass: "status"),
            GameMove(name: "Razor Leaf", power: 55, pp: 25, maxPP: 25, moveId: 75, type: "grass", damageClass: "physical")]
        let (window, host) = try host([bulbasaur, pikachu], relearnable: { $0 == bulbasaur.id ? list : [] }) { _, _, _ in false }
        defer { window.close() }
        try save(host, "move-relearner-party.png")
        try press(36, in: window)
        for _ in 0..<4 { try press(125, in: window) } // Down past the first page.
        try save(host, "move-relearner-list-scrolled.png")
    }

    /// ↓ past the last move reaches the bottom row (ov68 cursor table: the list leads to RETURN); ←/→ walk it.
    @Test func arrowKeysReachTeachAndReturn() throws {
        let pet = try HGSSBattleFixture.pokemon("Bulbasaur", level: 20, moves: ["Vine Whip"])
        var backs = 0, taught = 0
        let (window, host) = try host([pet], relearnable: { [tackle] _ in [tackle] }, onBack: { backs += 1 }) { _, _, _ in taught += 1; return true }
        defer { window.close() }
        try press(36, in: window) // Party → move list.
        try press(125, in: window) // ↓ past Tackle: TEACH.
        try save(host, "move-relearner-teach-focus.png")
        try press(36, in: window) // TEACH opens the learn flow like Enter on the row.
        try press(53, in: window) // Later: back to the list, still on TEACH.
        try press(124, in: window) // → RETURN.
        try save(host, "move-relearner-return-focus.png")
        try press(36, in: window) // RETURN: back to the party.
        #expect(taught == 0 && backs == 0)
        try press(125, in: window) // ↓ from the only card: the party's RETURN.
        try press(36, in: window)
        #expect(backs == 1)
    }

    @Test func nothingToRememberStaysOnThePartyAndBackLeaves() throws {
        let pet = try HGSSBattleFixture.pokemon("Bulbasaur", level: 20, moves: ["Vine Whip"])
        var backs = 0, taught = 0
        let (window, _) = try host([pet], relearnable: { _ in [] }, onBack: { backs += 1 }) { _, _, _ in taught += 1; return true }
        defer { window.close() }
        try press(36, in: window)
        try press(36, in: window)
        #expect(taught == 0 && backs == 0)
        try press(53, in: window)
        #expect(backs == 1)
    }

    @Test func givingUpOnTheMoveReturnsWithoutTeaching() throws {
        let pet = try HGSSBattleFixture.pokemon("Bulbasaur", level: 20, moves: ["Vine Whip"])
        var backs = 0, taught = 0
        let (window, _) = try host([pet], relearnable: { [tackle] _ in [tackle] }, onBack: { backs += 1 }) { _, _, _ in taught += 1; return true }
        defer { window.close() }
        try press(36, in: window) // Party.
        try press(36, in: window) // Tackle.
        try press(53, in: window) // Esc on the invitation: later.
        try press(53, in: window) // Move list → party.
        try press(53, in: window) // Party → bag.
        #expect(taught == 0 && backs == 1)
    }

    @Test func lastReceiptPageSaysRemembered() {
        let growl = GameMove(name: "Growl", power: 0, pp: 40, maxPP: 40, moveId: 45, type: "normal", damageClass: "status")
        let pages = MoveRelearnerPanel.receipt(pokemon: "이상해씨", previous: [tackle], current: [tackle, growl], remembered: growl)
        #expect(pages == ["이상해씨는\n잊고 있던 울음소리를 떠올렸다!"])
        let swapped = MoveRelearnerPanel.receipt(pokemon: "이상해씨", previous: [tackle], current: [growl], remembered: growl)
        #expect(swapped.count == 4 && swapped[3] == "이상해씨는\n잊고 있던 울음소리를 떠올렸다!")
    }

    /// An arrow on the "nothing to remember" line closes it and moves the cursor in one press.
    @Test func arrowMovesPastTheNothingToRememberLine() throws {
        let empty = try HGSSBattleFixture.pokemon("Bulbasaur", level: 20, moves: ["Vine Whip"])
        let other = try HGSSBattleFixture.pokemon("Pikachu", level: 12, moves: ["Thunder Shock"])
        var taught: [(Int, UUID, Int)] = []
        let (window, host) = try host([empty, other], relearnable: { [tackle] in $0 == other.id ? [tackle] : [] }) { taught.append(($0, $1, $2)); return true }
        defer { window.close() }
        try press(36, in: window) // Empty Bulbasaur: the notice, in the full-width HGSS party message window.
        try save(host, "move-relearner-party-notice.png")
        try press(124, in: window) // → Pikachu.
        try press(36, in: window) // Move list: Tackle.
        try press(36, in: window) // "wants to remember".
        try press(36, in: window) // "learn a new move?"
        try press(126, in: window); try press(36, in: window) // YES.
        #expect(taught.count == 1 && taught.first?.1 == other.id && taught.first?.2 == 1)
    }
}
