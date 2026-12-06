import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

@MainActor
@Suite(.serialized)
struct BattleSelectPokemonClickTests {
    /// The battle party's select-Pokémon screen: a click on a button's label ("능력치를 본다", "기술을 본다", "교체한다")
    /// presses that button, as a click beside the label does (user report 2026-12-06: the two bottom buttons ignored
    /// clicks).
    @Test func clickingAButtonsLabelPressesIt() async throws {
        final class Box { var pressed: [Int] = [] }
        let box = Box()
        let screen = HGSSBattleSelectPokemonScreen(pokemon: GamePokemon(species: "Alakazam", level: 40), icon: Color.clear,
            selectedIndex: 0, message: nil, onSelect: { box.pressed.append($0) })
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: screen)
        window.orderFrontRegardless()
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        // Window points from the bottom left: the labels' centres, 「교체한다」 at (256, 166), 「능력치를 본다」 at
        // (104, 36) and 「기술을 본다」 at (312, 36) on the 512 × 384 canvas; the unlabelled return button at (472, 40).
        for point in [NSPoint(x: 256, y: 166), NSPoint(x: 104, y: 36), NSPoint(x: 312, y: 36), NSPoint(x: 472, y: 40)] {
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 1)))
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(box.pressed == [0, 1, 2, 3], "pressed \(box.pressed)")
    }
}
