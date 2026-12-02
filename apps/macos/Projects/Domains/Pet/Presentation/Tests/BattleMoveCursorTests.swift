import AppKit
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// HGSS keeps one fight-menu cursor per battler slot in the battle's own data (BattleInput_CursorSave_FightMenu,
/// battle_input.c): the next turn opens on the last move chosen, a switch-in keeps that slot, a slot without a move
/// falls back to the first (BattleInput_CursorMove_FightMenu), and the next battle starts on the first move again.
@MainActor
struct BattleMoveCursorTests {
    @Test func theMoveCursorLastsForOneBattle() async throws {
        let bundle = Bundle(for: FakeRecoveryStore.self)
        let charmander = try HGSSBattleFixture.pokemon("Charmander", level: 19, moves: ["Scratch", "Growl", "Ember", "Smokescreen"])
        let pidgey = try HGSSBattleFixture.pokemon("Pidgey", level: 5, moves: ["Tackle", "Sand Attack"])
        let rattata = try HGSSBattleFixture.pokemon("Rattata", level: 19, moves: ["Tackle", "Tail Whip", "Quick Attack"])
        let store = try FakeRecoveryStore(party: [charmander, pidgey, rattata], item: .potion)
        store.game.setTrainer(name: "Gold", appearance: .male)
        store.game.chooseActive(charmander.id)
        store.game.battle = BattleState(wild: GamePokemon(species: "Seaking", level: 30), log: "")

        let app = NSApplication.shared, existing = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, bundle))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        try await settle()
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await settle(1)
        let panel = try #require(app.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        defer { panel.close() }
        func press(_ codes: UInt16..., command: String? = nil) async throws {
            for code in codes {
                let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                    timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                    charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
                #expect(GameKeyboardRouter.shared.route(event, in: panel))
                try await settle()
            }
        }
        // The fake store plays no turn: a played line, once read, brings the command screen back as the next turn would.
        func nextTurn(switchingTo id: UUID? = nil) async throws {
            if let id { store.game.activeID = id } // A switch-in, as the battle swaps the active Pokémon.
            store.localBattleSteps = [.init(player: try #require(store.game.active), opponent: try #require(store.game.battle?.wild), message: "")]
            try await settle()
            store.localBattleSteps = []
            try await settle(1)
        }
        let down: UInt16 = 125, enter: UInt16 = 36
        try await press(19, command: "2") // The battle, on 싸운다, once its entrance has played.
        try await settle(8)
        try await press(enter, down, enter) // Ember, the third move.
        #expect(store.usedMoves == [2])
        try await nextTurn()
        try await press(enter, enter) // The next turn's FIGHT opens on Ember.
        try await nextTurn(switchingTo: rattata.id)
        try await press(enter, enter) // A switch-in keeps the slot.
        try await nextTurn(switchingTo: pidgey.id)
        try await press(enter, enter) // Pidgey has no third move: the first one.
        try await nextTurn(switchingTo: charmander.id)
        try await press(enter, down, enter)
        #expect(store.usedMoves == [2, 2, 2, 0, 2])

        store.game.battle = nil
        try await settle()
        store.game.battle = BattleState(wild: GamePokemon(species: "Goldeen", level: 30), log: "")
        try await settle()
        try await press(19, command: "2")
        try await settle(8)
        try await press(enter, enter) // A new battle starts on the first move.
        #expect(store.usedMoves.last == 0)
    }
}
