import AppKit
import CoreText
@testable import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class TrainerEntranceResources: NSObject {}

/// A gauge trainer's battle start: the trainer slides in and challenges before the first Pokémon, whether or not the
/// start receipt already holds entry-ability lines (user report 2026-12-06: the Pokémon appeared with no entrance).
@MainActor
@Suite(.serialized)
struct TrainerEntranceStartStepTests {
    /// 배틀하기 on the field question, then the store's start command as `TokenUsageStore.startBattle` runs it:
    /// in flight, a save, then the game, its steps and the entrance marker in one change (`finishLocalCommand`).
    @Test(arguments: [false, true])
    func gaugeTrainerEntrancePlaysAfterBattleNow(leadIntimidates: Bool) async throws {
        let store = try FakeRecoveryStore(party: [GamePokemon(species: "Squirtle", level: 20)], item: .potion)
        store.game.setTrainer(name: "Gold", appearance: .male)
        var lead = GamePokemon(species: "Gyarados", level: 20)
        lead.ability = leadIntimidates
            ? GameAbility(catalogVersion: "test", dexNumber: 130, slot: 1, abilityId: 22, identifier: "intimidate", displayName: "위협", supported: true)
            : GameAbility(catalogVersion: "test", dexNumber: 130, slot: 1, abilityId: 0, identifier: "none", displayName: "없음", supported: false)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(store.game)) as? [String: Any])
        json["pendingEncounter"] = [
            "pokemon": try JSONSerialization.jsonObject(with: JSONEncoder().encode(lead)),
            "createdAt": 1_000,
            "trainer": ["classID": "youngster", "remainingOpponents": []],
        ]
        store.game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        var steps: [LocalBattleStep] = []
        store.onStartBattle = { [unowned store] in
            store.gameCommandInFlight = true
            defer { store.gameCommandInFlight = false }
            try? await Task.sleep(for: .milliseconds(150))
            var game = store.game
            game.performLocalCommand(.startBattle, seed: 1) { steps.append($0) }
            store.game = game
            store.localBattleSteps = steps
            if game.battle?.gym != nil { store.gymEntranceOpponentID = game.battle?.wild.id }
        }

        let existing = Set(NSApplication.shared.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, try resources()))
        // Off screen: nothing appears on the desktop.
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 160, height: 160),
                              styleMask: .borderless, backing: .buffered, defer: false)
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
        let panel = try #require(NSApplication.shared.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        panel.setFrameOrigin(NSPoint(x: -4000, y: -3000))
        defer { panel.close() }
        func press(_ code: UInt16, command: String? = nil) async throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: panel))
            try await settle()
        }
        try await press(19, command: "2") // The encounter field asking about the youngster; the cursor is on 배틀하기.
        try await press(36)
        for _ in 0..<150 where !store.acknowledgedEntrances.contains(store.game.battle?.wild.id ?? UUID()) {
            try await settle(0.1)
        }
        let opponent = try #require(store.game.battle?.wild.id)
        #expect(store.game.battle?.gym?.gymId == "trainer-youngster")
        #expect(steps.first?.startsBattle == (leadIntimidates ? true : nil))
        // `playBattleEntrance` acknowledges the entrance only after it played.
        #expect(store.acknowledgedEntrances.contains(opponent), "entrance skipped; steps: \(steps.map(\.message))")
    }

    /// Closing the panel mid-entrance (Esc, or a click in another app while working) and opening it again: the trainer
    /// entrance has not finished, so it must still play instead of leaving the first Pokémon standing.
    @Test func gaugeTrainerEntranceSurvivesClosingThePanel() async throws {
        let store = try FakeRecoveryStore(party: [GamePokemon(species: "Squirtle", level: 20)], item: .potion)
        store.game.setTrainer(name: "Gold", appearance: .male)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(store.game)) as? [String: Any])
        json["pendingEncounter"] = [
            "pokemon": try JSONSerialization.jsonObject(with: JSONEncoder().encode(GamePokemon(species: "Rattata", level: 20))),
            "createdAt": 1_000,
            "trainer": ["classID": "youngster", "remainingOpponents": []],
        ]
        store.game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        store.onStartBattle = { [unowned store] in
            store.gameCommandInFlight = true
            defer { store.gameCommandInFlight = false }
            try? await Task.sleep(for: .milliseconds(150))
            var game = store.game, steps: [LocalBattleStep] = []
            game.performLocalCommand(.startBattle, seed: 1) { steps.append($0) }
            store.game = game
            store.localBattleSteps = steps
            if game.battle?.gym != nil { store.gymEntranceOpponentID = game.battle?.wild.id }
        }
        let existing = Set(NSApplication.shared.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, try resources()))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 160, height: 160),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ seconds: TimeInterval = 0.3) async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(seconds))
        }
        func openPanel() async throws -> NSWindow {
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 60), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
            try await settle(1)
            let panel = try #require(NSApplication.shared.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
            panel.setFrameOrigin(NSPoint(x: -4000, y: -3000))
            return panel
        }
        func press(_ code: UInt16, in panel: NSWindow, command: String? = nil) async throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command == nil ? [] : .command,
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: command ?? "",
                charactersIgnoringModifiers: command ?? "", isARepeat: false, keyCode: code))
            #expect(GameKeyboardRouter.shared.route(event, in: panel))
            try await settle()
        }
        var panel = try await openPanel()
        try await press(19, in: panel, command: "2")
        try await press(36, in: panel) // 배틀하기
        for _ in 0..<60 where store.game.battle == nil { try await settle(0.1) }
        let opponent = try #require(store.game.battle?.wild.id)
        try await settle(0.4) // The trainer is sliding in.
        #expect(store.acknowledgedEntrances.isEmpty)
        try await press(53, in: panel) // Esc hides the panel mid-entrance.
        #expect(!panel.isVisible)
        #expect(!store.acknowledgedEntrances.contains(opponent), "the unfinished entrance was acknowledged when the panel closed")
        #expect(store.gymEntranceOpponentID == opponent)
        try await settle(1)
        #expect(store.acknowledgedEntrances.isEmpty) // Nothing plays while the panel is closed.
        panel = try await openPanel()
        defer { panel.close() }
        try await press(19, in: panel, command: "2") // 배틀 진행 중 → the battle screen.
        // Acknowledged only once the reopened panel has played the whole trainer entrance.
        for _ in 0..<150 where !store.acknowledgedEntrances.contains(opponent) { try await settle(0.1) }
        #expect(store.acknowledgedEntrances == [opponent])
        #expect(store.gymEntranceOpponentID == nil)
    }

    /// Clicking through a boss's opening lines goes straight to the entrance: both Pokémon and their HP bars showed for one
    /// frame between the last line and the trainer sliding in (user report 2026-12-22).
    @Test func thePokemonStayHiddenBetweenTheOpeningLinesAndTheEntrance() async throws {
        let store = try FakeRecoveryStore(party: [GamePokemon(species: "Squirtle", level: 80)], item: .potion)
        store.game.setTrainer(name: "Gold", appearance: .male)
        store.game.earnedGymBadges = GymBadge.allCases.map { .init(badge: $0, earnedAt: .distantPast) }
        store.game.earnedJohtoBadges = JohtoGymBadge.allCases.map { .init(badge: $0, earnedAt: .distantPast) }
        var steps: [LocalBattleStep] = []
        store.game.performLocalCommand(.startJohtoBoss(.will), seed: 1) { steps.append($0) }
        #expect(steps.count > 1 && steps.allSatisfy { $0.trainerAppearance == .fieldDialogue })
        store.localBattleSteps = steps
        store.gymEntranceOpponentID = store.game.battle?.wild.id
        let existing = Set(NSApplication.shared.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store).environment(\.hgssAssetBundle, try resources()))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 160, height: 160),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(1.5))
        let panel = try #require(NSApplication.shared.windows.first { $0 is NSPanel && $0.isVisible && !existing.contains($0.windowNumber) })
        panel.setFrameOrigin(NSPoint(x: -4000, y: -3000))
        defer { panel.close() }
        let view = try #require(panel.contentView)
        /// The upper left of the battle screen, where the foe's HP bar sits.
        func foeBar() throws -> Data {
            view.layoutSubtreeIfNeeded()
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let image = try #require(bitmap.cgImage)
            let area = CGRect(x: 0, y: 0, width: image.width * 2 / 5, height: image.height / 6)
            let bar = try #require(image.cropping(to: area))
            return try #require(NSBitmapImageRep(cgImage: bar).tiffRepresentation)
        }
        let opening = try foeBar()
        for _ in 0..<60 where !store.localBattleSteps.isEmpty {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
            _ = GameKeyboardRouter.shared.route(event, in: panel)
            // Drawn at once, before the entrance task has run.
            #expect(try foeBar() == opening, "\(store.localBattleSteps.count) lines left")
            try await Task.sleep(for: .milliseconds(60))
        }
        #expect(store.localBattleSteps.isEmpty)
    }

    private func resources() throws -> Bundle {
        let bundle = Bundle(for: TrainerEntranceResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return bundle
    }
}
