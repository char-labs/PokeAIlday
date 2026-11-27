import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

/// Every on-screen button must be reachable with the arrow keys and pressed with Enter
/// (hgss-ui-layout rule, 2026-11-27 audit). One test per screen that used to be mouse-only.
@MainActor
struct ButtonKeyboardReachTests {
    private func host<V: View>(_ view: V) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.colorScheme, .light))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        return window
    }

    private func press(_ keyCode: UInt16, in window: NSWindow) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
        #expect(GameKeyboardRouter.shared.route(event, in: window))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }

    private let down: UInt16 = 125, up: UInt16 = 126, right: UInt16 = 124, enter: UInt16 = 36

    @Test func machineTeachingReturnFollowsTheParty() throws {
        var backs = 0
        let party = ["Squirtle", "Pikachu"].map { GamePokemon(species: $0, level: 5) }
        let window = host(MachineTeachingPanel(item: .tm03, party: party, canUse: true, icon: { _ in AnyView(Color.clear) },
            onBack: { backs += 1 }, onTeach: { _, _ in false }))
        defer { window.close() }
        try press(down, in: window); try press(down, in: window) // Squirtle → Pikachu → RETURN.
        try press(enter, in: window)
        #expect(backs == 1)
    }

    @Test func evolutionStoneReturnFollowsTheChoices() throws {
        var backs = 0
        let vulpix = GamePokemon(species: "Vulpix", level: 20)
        let choice = EvolutionStonePanel.Choice(pokemon: vulpix, target: try #require(KantoSpecies.species(named: "Ninetales")))
        let window = host(EvolutionStonePanel(item: .fireStone, choices: [choice], sprite: { _ in nil },
            onBack: { _ in backs += 1 }, onUse: { _, _ in nil }))
        defer { window.close() }
        try press(down, in: window) // Past the only choice: RETURN.
        try press(enter, in: window)
        #expect(backs == 1)
        try press(up, in: window) // Back on the choice; Enter now asks to confirm instead of leaving.
        try press(enter, in: window)
        #expect(backs == 1)
    }

    @Test func updateScreenWalksEveryButton() throws {
        var retries = 0, laters = 0
        let release = AppUpdateRelease(id: UUID(), version: "0.2.6", buildNumber: 2, minimumOSVersion: "14.0.0", architecture: "universal",
            artifactURL: URL(string: "https://updates.example.test/app.zip")!, artifactBytes: 100, sha256: String(repeating: "a", count: 64),
            edSignature: Data(repeating: 1, count: 64).base64EncodedString(), releaseNotes: "")
        var state = AppUpdateDisplayState()
        state.policy = AppUpdatePolicy(decision: .optional, currentBuild: 1, minimumSupportedBuild: 0, policyVersion: 1, targetRelease: release)
        state.stage = .available; state.visible = true; state.installationConfigured = true
        let window = host(HGSSAppUpdateView(state: state, onInstall: {}, onRetry: { retries += 1 }, onLater: { laters += 1 }, onCancel: {}))
        defer { window.close() }
        // UPDATE starts focused when it can install; RETRY and LATER follow it.
        if state.canInstall { try press(right, in: window) }
        try press(enter, in: window)
        #expect(retries == 1)
        try press(right, in: window)
        try press(enter, in: window)
        #expect(laters == 1)
    }

    @Test func battlePartyButtonsFollowTheCards() {
        // Six cards, then CANCEL (6) and RUN (7); a forced switch has only RUN (6).
        #expect(HGSSGymPartyPicker.cursor(after: .down, from: 5, count: 6, forced: false) == 6)
        #expect(HGSSGymPartyPicker.cursor(after: .right, from: 6, count: 6, forced: false) == 7)
        #expect(HGSSGymPartyPicker.cursor(after: .up, from: 7, count: 6, forced: false) == 5)
        #expect(HGSSGymPartyPicker.cursor(after: .down, from: 1, count: 2, forced: true) == 2)
        #expect(HGSSGymPartyPicker.cursor(after: .right, from: 2, count: 2, forced: true) == 2)
        #expect(HGSSGymPartyPicker.cursor(after: .number(1), from: 7, count: 6, forced: false) == 0)
    }
}
