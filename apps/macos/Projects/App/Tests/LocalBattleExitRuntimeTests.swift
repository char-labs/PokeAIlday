import AppKit
import GameNotifications
import PetDomain
import PetPresentation
import SwiftUI
import Testing
import TokenUsageTracking

@MainActor
struct LocalBattleExitRuntimeTests {
    @Test func exitFollowsXPAndResultsOnceButNotAnIntermediateGymKO() async throws {
        for (continuesGym, chargesFirst) in [(false, false), (true, false), (false, true)] {
            let suite = "xp-exit-\(UUID())", folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let defaults = try #require(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
            var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
            // With a Trainer Card already made, the menu after the battle is not covered by the make-your-card question.
            game.setTrainer(name: "Gold", appearance: .male)
            var player = try #require(game.active)
            player.moves = [
                chargesFirst
                    ? .init(name: "Solar Beam", power: 120, pp: 10, maxPP: 10, moveId: 76, type: "grass", damageClass: "special")
                    : .init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")
            ]
            var foe = GamePokemon(species: "Rattata", level: 20); foe.hp = 1
            foe.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
            var battle = BattleState(wild: foe, log: "")
            battle.localRandomState = 1; battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
            battle.playerConditions = ["ability-entered": 1]; battle.opponentConditions = ["ability-entered": 1]
            battle.experienceParticipantIDs = [player.id]
            if continuesGym { battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [foe], opponentCount: 2) }
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
            json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
            json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
            game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
            let url = folder.appendingPathComponent("game.json")
            try LocalGameSaveStore(url: url).save(game)
            func loadStore() -> TokenUsageStore {
                TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: ExitTestNotificationTransport(),
                    reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
            }
            var store = loadStore()
            if chargesFirst {
                store.useMove(at: 0)
                let charge = try #require(store.localBattleSteps.first { $0.playerActs && $0.move?.moveId == 76 })
                #expect(charge.playsMoveAnimation && charge.animationVariant == 0)
                #expect(store.game.battle?.wild.hp == 1)
                #expect(store.game.active?.moves[0].pp == 9)
                #expect(store.game.battle?.playerConditions?["charging-move"] == 76)
                for _ in 0..<20 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
                #expect(store.localBattleSteps.isEmpty)
                store = loadStore()
                #expect(store.game.battle?.playerConditions?["charging-move"] == 76)
            }
            store.useMove(at: 0)
            if chargesFirst {
                let release = try #require(store.localBattleSteps.first { $0.playerActs && $0.move?.moveId == 76 })
                #expect(release.playsMoveAnimation && release.animationVariant == 1)
                #expect(release.initialOpponentHP == 1 && release.opponent.hp == 0)
                #expect(store.game.active?.moves[0].pp == 9)
            }
            let awardIndex = try #require(store.localBattleSteps.firstIndex { $0.experienceAward != nil })
            #expect(store.localBattleSteps[awardIndex].experienceRecipient?.id == player.id)
            #expect(store.localBattleSteps.filter(\.fadesBattleOut).count == (continuesGym ? 0 : 1))
            if !continuesGym {
                #expect(store.localBattleSteps.last?.fadesBattleOut == true)
                #expect(awardIndex < store.localBattleSteps.count - 2)
            }
            let committed = store.game
            store.useMove(at: 0)
            #expect(store.game == committed)
            var expected = committed
            for pet in committed.pokemon {
                for move in pet.learning?.pending ?? [] {
                    if let moveID = move.moveId { expected.chooseLocalMove(pokemonID: pet.id, moveID: moveID, slot: -1, afterDefeating: foe.id) }
                }
            }
            func finishDialogue() {
                for _ in 0..<500 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
            }
            if !continuesGym, !chargesFirst {
                try await expectMenuAfterDialogue(store: store, finishDialogue: finishDialogue)
            } else {
                finishDialogue()
            }
            #expect(store.game == expected)
            #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == expected)
        }
    }

    private func expectMenuAfterDialogue(store: TokenUsageStore, finishDialogue: () -> Void) async throws {
        let app = NSApplication.shared
        let existingWindowNumbers = Set(app.windows.map(\.windowNumber))
        let host = NSHostingView(rootView: PetView(tokenUsageStore: store))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        window.orderFront(nil)

        func waitUntil(_ condition: () -> Bool) async throws -> Bool {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(2))
            while !condition(), clock.now < deadline {
                host.layoutSubtreeIfNeeded()
                try await clock.sleep(for: .milliseconds(20))
            }
            return condition()
        }
        func visiblePanel() -> NSWindow? {
            app.windows.first { $0 is NSPanel && $0.isVisible && !existingWindowNumbers.contains($0.windowNumber) }
        }
        let didOpen = try await waitUntil { visiblePanel() != nil }
        try #require(didOpen)
        let panel = try #require(visiblePanel())
        try #require(panel.frame.height > panel.frame.width)
        finishDialogue()
        let didReturnToMenuSize = try await waitUntil { panel.isVisible && panel.frame.height < panel.frame.width }
        #expect(didReturnToMenuSize)

        // Esc on the main menu closes the panel. On the encounter waiting screen it only opens the menu.
        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "\u{1B}",
            charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        app.sendEvent(escape)
        let didCloseOnEscape = try await waitUntil { !panel.isVisible }
        #expect(didCloseOnEscape)
    }
}

@MainActor
struct WildOfferRunRuntimeTests {
    /// Spec 2026-12-02-wild-waiting-field-and-party: 도망 before the battle starts lets the wild Pokémon go, says so and
    /// fades the battle out, as running does in a battle.
    @Test func runningFromTheOfferEndsTheEncounterWithTheEscapeLine() throws {
        let suite = "offer-run-\(UUID())", folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
        game.setTrainer(name: "Gold", appearance: .male)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        let foe = GamePokemon(species: "Psyduck", level: 27)
        json["pendingEncounter"] = ["pokemon": try JSONSerialization.jsonObject(with: JSONEncoder().encode(foe)), "createdAt": 0]
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: ExitTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        #expect(store.game.pendingEncounter != nil)
        store.runAway()
        #expect(store.game.pendingEncounter == nil && store.game.battle == nil)
        #expect(store.localBattleSteps.map(\.message).contains(L10n.t("무사히 도망쳤다!")))
        #expect(store.localBattleSteps.filter(\.fadesBattleOut).count == 1)
        #expect(store.localBattleSteps.allSatisfy { $0.opponent.id == foe.id })
    }
}

@MainActor
private final class ExitTestNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
