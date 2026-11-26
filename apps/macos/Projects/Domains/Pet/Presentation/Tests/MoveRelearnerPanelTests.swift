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
                                      onBack: onBack, onRelearn: onRelearn)
            .environment(\.colorScheme, .light).environment(\.hgssAssetBundle, bundle)
        let host = NSHostingView(rootView: AnyView(view))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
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
        let (window, host) = try host([pet], relearnable: { [tackle] _ in [tackle] }) { taught.append(($0, $1, $2)); return true }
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
}
