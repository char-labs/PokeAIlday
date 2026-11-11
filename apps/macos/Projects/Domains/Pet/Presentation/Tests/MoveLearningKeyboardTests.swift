import AppKit
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

@MainActor
struct MoveLearningKeyboardTests {
    @Test func replacementUsesProductionKeyboardRoutingInBothContexts() throws {
        var pokemon = GamePokemon(species: "Bulbasaur", level: 28)
        pokemon.moves = [79, 77, 36, 75].compactMap { id in LocalMoveCatalog.data.moves.first { $0.moveId == id } }
        let move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 74 })
        for inBattle in [false, true] {
            var choices: [Int] = []
            let view = MoveLearningPanel(pokemon: pokemon, move: move, onLearn: { _, slot in choices.append(slot) },
                onLater: {}, inBattle: inBattle, flow: MoveLearningFlow(inBattle: inBattle, phase: .replacement))
            let host = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: inBattle ? 768 : 384),
                styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.close() }
            func settle() {
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.03))
            }
            func press(_ code: UInt16) throws {
                let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                    charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
                #expect(GameKeyboardRouter.shared.route(event, in: window))
                settle()
            }
            settle()
            try press(125)
            try press(36)
            if !inBattle {
                #expect(choices.isEmpty)
                try press(126)
                try press(36)
            }
            #expect(choices == [1])
        }
    }
}
