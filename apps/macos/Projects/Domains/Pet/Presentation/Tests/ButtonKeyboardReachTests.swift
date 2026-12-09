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

    /// Spec 2026-11-28-gym-challenge-confirmation: the challenge/forfeit question starts on the cancel button, so a
    /// second Enter does not start (or forfeit) the battle; → reaches the action.
    @Test func confirmationStartsOnCancelAndReachesTheAction() throws {
        struct Harness: View {
            @State var cursor = 0
            let onCancel: () -> Void, onConfirm: () -> Void
            var body: some View {
                HGSSConfirmationPanel(title: "웅에게 도전할까요?", cancelTitle: "그만둔다", confirmTitle: "도전한다",
                                      cursor: $cursor, onCancel: onCancel, onConfirm: onConfirm)
            }
        }
        var cancels = 0, confirms = 0
        let window = host(Harness(onCancel: { cancels += 1 }, onConfirm: { confirms += 1 }))
        defer { window.close() }
        try press(enter, in: window)
        #expect(cancels == 1 && confirms == 0)
        // The action sits above the cancel choice, as YES above NO in the HGSS field window.
        try press(up, in: window)
        try press(enter, in: window)
        #expect(confirms == 1)
        try press(53, in: window) // Esc
        #expect(cancels == 2)
    }

    @Test func confirmationPagesItsMessageBeforeTheChoice() throws {
        struct Harness: View {
            @State var cursor = 0
            let onCancel: () -> Void, onConfirm: () -> Void
            var body: some View {
                HGSSConfirmationPanel(title: "포기하면 패배로 처리돼요.", details: ["소지금 일부를 잃어요.", "포켓몬은 회복되지 않아요."],
                                      cancelTitle: "계속 싸운다", confirmTitle: "패배를 받아들인다",
                                      cursor: $cursor, onCancel: onCancel, onConfirm: onConfirm)
            }
        }
        var cancels = 0, confirms = 0
        let window = host(Harness(onCancel: { cancels += 1 }, onConfirm: { confirms += 1 }))
        defer { window.close() }
        try press(up, in: window) // No choice on the first page.
        try press(enter, in: window) // Turns to the second page.
        #expect(cancels == 0 && confirms == 0)
        try press(up, in: window)
        try press(enter, in: window)
        #expect(confirms == 1 && cancels == 0)
    }

    @Test func machineTeachingReturnFollowsTheParty() throws {
        var backs = 0
        let party = ["Squirtle", "Pikachu"].map { GamePokemon(species: $0, level: 5) }
        let window = host(MachineTeachingPanel(item: .tm03, party: party, canUse: true, icon: { _ in AnyView(Color.clear) },
            onBack: { backs += 1 }, onTeach: { _, _ in false }))
        defer { window.close() }
        try press(down, in: window) // Two-column party grid: below the only row is RETURN.
        try press(enter, in: window)
        #expect(backs == 1)
    }

    /// HGSS stone party menu: ↓ past the row is CANCEL, an ABLE! Pokémon starts the evolution scene with no
    /// question (the stone is used at its congratulations), and an UNABLE! one shows "no effect" and returns to the bag.
    @Test func evolutionStonePartyFollowsTheOriginal() throws {
        var backs: [UUID?] = [], uses = 0
        let vulpix = GamePokemon(species: "Vulpix", level: 20), pidgey = GamePokemon(species: "Pidgey", level: 20)
        let ninetales = try #require(KantoSpecies.species(named: "Ninetales"))
        func panel() -> some View {
            EvolutionStonePanel(item: .fireStone, party: [vulpix, pidgey],
                target: { $0.id == vulpix.id ? ninetales : nil }, icon: { _ in AnyView(Color.clear) },
                onBack: { backs.append($0) }, onUse: { _, _ in uses += 1; return nil })
        }
        let cancel = host(panel())
        try press(down, in: cancel) // Below the only row: CANCEL.
        try press(enter, in: cancel)
        cancel.close()
        #expect(backs == [nil])

        let able = host(panel())
        try press(enter, in: able) // Vulpix: the scene starts at once.
        try press(53, in: able) // Esc: a stone evolution cannot be stopped, and the scene does not leave either.
        #expect(backs == [nil] && uses == 0)
        // Closing the panel before the congratulations saves nothing: the stone and Vulpix stay as they were.
        able.contentView = nil
        able.close()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        #expect(backs == [nil] && uses == 0)

        let unable = host(panel())
        try press(right, in: unable) // Pidgey: "It won't have any effect." then the bag.
        try press(enter, in: unable)
        #expect(backs == [nil])
        try press(enter, in: unable)
        unable.close()
        #expect(backs == [nil, nil] && uses == 0)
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
