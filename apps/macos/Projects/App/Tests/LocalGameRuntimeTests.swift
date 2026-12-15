import AppKit
import Foundation
import PetDomain
import GameNotifications
import PetPresentation
import SwiftUI
import Testing
import TokenUsageTracking

@MainActor
struct LocalGameRuntimeTests {
    @Test(.enabled(if: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion))
    func petReportsRoamingActivitySeparatelyFromLandingBounds() async throws {
        _ = NSApplication.shared
        let suite = "walking-activity-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let saveURL = folder.appendingPathComponent("game.json")
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 8)
        try LocalGameSaveStore(url: saveURL).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: saveURL,
            notificationTransport: LocalTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        let sprite = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(rect: rect).fill()
            return true
        }
        var walkingStates: [Bool] = []
        var walkingBounds: CGRect?
        let view = PetView(tokenUsageStore: store, sprite: { _ in sprite },
            onRoamingActivityChange: { walkingStates.append($0) },
            onWalkingBoundsChange: { walkingBounds = $0 })
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 160, height: 160),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        defer { window.close() }
        window.orderFront(nil)

        for (index, active) in [false, true, false, true].enumerated() {
            store.isAgentActive = active
            for _ in 0..<40 where walkingStates.count <= index || walkingBounds == nil {
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(walkingStates.last == active)
            try #require(walkingBounds != nil)
        }
    }

    @Test(arguments: ["com.anthropic.claudefordesktop", "dev.kdrag0n.MacVirt"])
    func desktopActivityStartsAndStopsPetMotion(bundleID: String) async throws {
        let suite = "desktop-motion-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 8)
        try LocalGameSaveStore(url: url).save(game)
        let computerUse = bundleID == "dev.kdrag0n.MacVirt"
        var sample = TokenUsageStore.DesktopSample(bundleID: bundleID, idleSeconds: computerUse ? 90 : 0,
            sessionActive: true, claudeComputerUseActive: computerUse)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")),
            readDesktopSample: { sample })
        let before = store.game
        store.start()
        for _ in 0..<60 where !store.isAgentActive { try await Task.sleep(for: .milliseconds(50)) }
        try #require(store.isAgentActive)
        sample = .init(bundleID: computerUse ? bundleID : "com.apple.Safari", idleSeconds: 0, sessionActive: true)
        for _ in 0..<80 where store.isAgentActive { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!store.isAgentActive)
        #expect(store.game == before)
    }

    /// Waits up to 10 s: Codex transcript folders are rescanned every 3 s (`folderRescanInterval`), so a 3 s
    /// wait could time out on a busy machine before the next rescan.
    @Test(arguments: ["com.openai.chat", "com.openai.codex"])
    func openAIDesktopMotionAndFinalXPRequireALocalTurn(bundleID: String) async throws {
        let suite = "confirmed-xp-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let codex = folder.appendingPathComponent("codex")
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        let log = codex.appendingPathComponent("session.jsonl")
        let saveURL = folder.appendingPathComponent("game.json")
        let store = TokenUsageStore(defaults: defaults, localSaveURL: saveURL,
            notificationTransport: LocalTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: codex),
            readDesktopSample: { .init(bundleID: bundleID, idleSeconds: 0, sessionActive: true) })
        store.chooseStarter("Squirtle")
        let experience = try #require(store.game.active?.progression.profile.experience)
        await store.observeDesktopEncounterActivity(bundleID: bundleID, idleSeconds: 0, sessionActive: true, now: Date())
        #expect(!store.isAgentActive)
        #expect(store.game.active?.progression.profile.experience == experience)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func event(_ payload: String) -> Data {
            Data(("{\"type\":\"event_msg\",\"timestamp\":\"\(formatter.string(from: Date()))\",\"payload\":{\(payload)}}\n").utf8)
        }
        let metadata = Data((#"{"type":"session_meta","payload":{"originator":"Codex Desktop","source":"vscode"}}"# + "\n").utf8)
        try (metadata + event(#""type":"task_started","turn_id":"turn""#)).write(to: log)
        store.start()
        for _ in 0..<200 where !store.isAgentActive { try await Task.sleep(for: .milliseconds(50)) }
        try #require(store.isAgentActive)
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: event(#""type":"task_complete","turn_id":"turn""#))
        for _ in 0..<200 where store.isAgentActive { try await Task.sleep(for: .milliseconds(50)) }
        try #require(!store.isAgentActive)
        #expect(store.game.active?.progression.profile.experience == experience)
        let finalUsage = event(#""type":"token_count","info":{"total_token_usage":{"input_tokens":1800,"cached_input_tokens":1000,"output_tokens":600},"last_token_usage":{"input_tokens":1800,"cached_input_tokens":1000,"output_tokens":600}}"#)
        try handle.write(contentsOf: finalUsage + finalUsage)
        for _ in 0..<200 where store.game.active?.progression.profile.experience == experience { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!store.isAgentActive)
        #expect(store.game.processedTokens == 600)  // a session's first call earns its output
        #expect(store.game.active?.progression.profile.experience == experience + 1)
        #expect(try LocalGameSaveStore(url: saveURL).load()?.snapshot.game == store.game)
    }

    @Test func dancesForCodexTurnWithoutUsageAndStopsOnCancellation() async throws {
        let suite = "confirmed-activity-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let codex = folder.appendingPathComponent("codex")
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        let log = codex.appendingPathComponent("session.jsonl")
        let store = TokenUsageStore(defaults: defaults, localSaveURL: folder.appendingPathComponent("game.json"),
            notificationTransport: LocalTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: codex),
            readDesktopSample: { .init(bundleID: nil, idleSeconds: 0, sessionActive: false) })
        store.chooseStarter("Squirtle")
        let experience = try #require(store.game.active?.progression.profile.experience)
        let timestamp = ISO8601DateFormatter().string(from: Date().addingTimeInterval(1))
        func event(_ type: String) -> Data {
            Data(("{\"type\":\"event_msg\",\"timestamp\":\"\(timestamp)\",\"payload\":{\"type\":\"\(type)\",\"turn_id\":\"turn-1\"}}\n").utf8)
        }
        try event("task_started").write(to: log)
        store.start()
        for _ in 0..<200 where !store.isAgentActive { try await Task.sleep(for: .milliseconds(50)) }
        try #require(store.isAgentActive)
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: event("turn_aborted"))
        for _ in 0..<200 where store.isAgentActive { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!store.isAgentActive)
        #expect(store.game.active?.progression.profile.experience == experience)
        #expect(store.game.encounterXP == 0)
    }

    @Test func preparedStarterIsSavedOnceAndFinishesBusyState() async throws {
        let suite = "prepared-starter-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url,
            notificationTransport: LocalTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        await store.prepareStarter("Charmander")
        let id = store.game.activeID
        #expect(store.game.active?.name == "Charmander")
        #expect(store.game.active?.progression.profile.level == 5)
        #expect(!store.gameCommandInFlight)
        await store.prepareStarter("Squirtle")
        #expect(store.game.activeID == id)
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    /// A new adventure makes the Trainer Card before the first Pokémon; both must survive a relaunch.
    @Test func trainerCardMadeBeforeTheStarterIsSavedAndKept() async throws {
        let suite = "trainer-card-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        func makeStore() -> TokenUsageStore {
            TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(),
                reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        }
        let store = makeStore()
        #expect(store.changeStorage { $0.setTrainer(name: "  ", appearance: .male) } == .invalid)
        #expect(store.changeStorage { $0.setTrainer(name: "Gold", appearance: .male) } == nil)
        let id = try #require(store.game.trainer?.id)
        let relaunched = makeStore()
        #expect(relaunched.game.trainer == store.game.trainer)
        #expect(relaunched.canChooseStarter)
        await relaunched.prepareStarter("Squirtle")
        #expect(relaunched.game.active?.name == "Squirtle")
        #expect(relaunched.game.adventureStartedAt != nil)
        #expect(relaunched.changeStorage { $0.setTrainer(name: "Lyra", appearance: .female) } == nil)
        let renamed = try #require(makeStore().game.trainer)
        #expect(renamed.name == "Lyra" && renamed.appearance == .female && renamed.id == id)
    }

    /// A release save from before the Trainer Card (four badges, no trainer) loads, takes a card, and keeps both.
    @Test func releaseSaveWithFourBadgesTakesATrainerCard() async throws {
        let suite = "trainer-card-upgrade-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        func makeStore() -> TokenUsageStore {
            TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(),
                reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        }
        let first = makeStore()
        await first.prepareStarter("Squirtle")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(first.game)) as? [String: Any])
        json["trainer"] = nil; json["adventureStartedAt"] = nil
        json["earnedGymBadges"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            [GymBadge.boulder, .cascade, .thunder, .rainbow].map { EarnedGymBadge(badge: $0, earnedAt: Date(timeIntervalSince1970: 1_790_000_000)) }))
        let old = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        try LocalGameSaveStore(url: url, cipher: LocalSaveKey.cipher).save(old)
        let upgraded = makeStore()
        #expect(upgraded.connectionIssue == nil)
        #expect(upgraded.game.needsTrainerCard && upgraded.game.gymBadgeTier == 4)
        #expect(upgraded.changeStorage { $0.setTrainer(name: "Gold", appearance: .male) } == nil)
        let relaunched = makeStore()
        #expect(relaunched.game.trainer?.name == "Gold" && !relaunched.game.needsTrainerCard)
        #expect(relaunched.game.earnedGymBadges == old.earnedGymBadges)
        #expect(relaunched.game.active?.id == old.activeID)
    }

    /// The bag and the Pokémon change in one save; a save that cannot be written leaves both as they were.
    @Test func heldItemChangesAreSavedTogetherOrNotAtAll() async throws {
        let suite = "held-item-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        func makeStore() -> TokenUsageStore {
            TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(),
                reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        }
        let store = makeStore()
        await store.prepareStarter("Squirtle")
        let id = try #require(store.game.activeID)
        let count = store.game.inventory.quantity(of: .potion)
        #expect(store.changeHeldItem { $0.giveItem(.potion, to: id) } == nil)
        let relaunched = makeStore()
        #expect(relaunched.game.active?.heldItem == "potion")
        #expect(relaunched.game.inventory.quantity(of: .potion) == count - 1)
        // Giving the item already held changes nothing, which is not a failed save.
        #expect(relaunched.changeHeldItem { $0.giveItem(.potion, to: id) } == nil)
        #expect(relaunched.changeHeldItem { $0.giveItem(.potion, to: id) } == nil)

        // A file where the directory was fails on any permission setup.
        try FileManager.default.removeItem(at: folder)
        try Data("not-a-directory".utf8).write(to: folder)
        #expect(relaunched.changeHeldItem { $0.takeItem(from: id) } == .notSaved)
        #expect(relaunched.game.active?.heldItem == "potion")
        #expect(relaunched.game.inventory.quantity(of: .potion) == count - 1)
    }

    @Test func gymVictoryAndBadgeAreSeparateDialoguePages() throws {
        let suite = "local-gym-dialogue-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 9)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        var pets = try #require(json["pokemon"] as? [[String: Any]])
        var progression = try #require(pets[0]["progression"] as? [String: Any])
        progression["profile"] = ["speciesName": "Squirtle", "level": 100, "experience": 10_000]
        pets[0]["progression"] = progression
        var stats = try #require(pets[0]["serverStats"] as? [String: Any])
        stats["values"] = [500, 500, 500, 500, 500, 500]
        pets[0]["serverStats"] = stats; pets[0]["hp"] = 500; json["pokemon"] = pets
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        store.startGym(.boulder)
        var pages: [String] = []
        for _ in 0..<20 where store.game.battle != nil {
            store.useMove(at: 0)
            if store.game.battle == nil { #expect(!store.canPresentMoveLearning) }
            for _ in 0..<500 {
                guard let step = store.localBattleSteps.first else { break }
                if !step.fadesBattleOut { pages.append(step.message) }
                advanceLocalBattleTestReceipt(store)
            }
        }
        #expect(store.game.battle == nil)
        #expect(Array(pages.suffix(5)) == ["웅에게 승리했다!", GymBadge.boulder.victoryDialogue, "상금으로 1680원을 손에 넣었다!", "그레이배지를 받았다!", "TM80 스톤샤워를 받았다!"])
        #expect(store.game.gymBadgeTier == 1)
        #expect(store.game.money == 6680)
        #expect(store.battleFeedback == nil)
        #expect(store.canPresentMoveLearning)
    }

    @Test func repeatedPoisonDialogueReturnsToBattleAfterOneOpponentAction() throws {
        let suite = "local-status-dialogue-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 9)
        var pet = try #require(game.active)
        pet.moves = [.init(name: "Poison Powder", power: 0, pp: 35, maxPP: 35, moveId: 77, type: "poison", damageClass: "status")]
        var foe = GamePokemon(species: "Snorlax", level: 30)
        foe.status = .poison
        foe.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
        var battle = BattleState(wild: foe, log: "")
        battle.playerStages = ["accuracy": 6]
        battle.localRandomState = 1
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([pet]))
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        let previousPP = try #require(store.game.active?.moves.first?.pp)
        store.useMove(at: 0)
        var pages: [String] = []
        for _ in 0..<500 {
            guard let page = store.localBattleSteps.first else { break }
            pages.append(page.message)
            advanceLocalBattleTestReceipt(store)
        }
        #expect(pages.contains { $0.contains("이미 독에 걸려 있다") })
        #expect(pages.filter { $0.contains("튀어오르기!") }.count == 1)
        #expect(pages.contains { $0.contains("독에 의해") })
        #expect(store.game.active?.moves.first?.pp == previousPP - 1)
        #expect(store.game.battle != nil)
        #expect(store.battleFeedback == nil)
        #expect(!store.canPresentMoveLearning)
    }

    @Test func battleDialogueLocksAdditionalActionsUntilRead() throws {
        let suite = "local-dialogue-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let store = TokenUsageStore(defaults: defaults, localSaveURL: folder.appendingPathComponent("game.json"), notificationTransport: LocalTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        store.chooseStarter("Squirtle")
        store.startGym(.boulder)
        store.useMove(at: 0)
        #expect(!store.localBattleSteps.isEmpty)
        let committed = store.game
        store.useMove(at: 0)
        store.purchase(.potion, quantity: 1)
        #expect(store.game == committed)
        for _ in 0..<500 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
        #expect(store.battleFeedback == nil)
    }
    @Test func separateProfileKeepsOnlineDataAndRestarts() async throws {
        let suite = "local-runtime-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let online = Data("preserve-online-state".utf8)
        defaults.set(online, forKey: "trainer-game")
        let url = folder.appendingPathComponent("game.json")
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        #expect(store.isLocalOnly)
        #expect(store.online == nil)
        #expect(store.game.pokemon.isEmpty)
        store.chooseStarter("Bulbasaur")
        store.purchase(.potion, quantity: 1)
        #expect(store.game.money == 4_700)
        #expect(store.game.potions == 3)
        #expect(defaults.data(forKey: "trainer-game") == online)
        let restarted = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        #expect(restarted.game == store.game)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("activity-outbox.json").path))
    }

    @Test func failedSaveDoesNotConsumeMoneyOrPublishStarter() throws {
        let suite = "local-failed-save-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let store = TokenUsageStore(defaults: defaults, localSaveURL: folder.appendingPathComponent("game.json"), notificationTransport: LocalTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        // A file where a directory is needed deterministically fails on any permission setup.
        // Startup already saved the analytics profile, so clear that folder first.
        try FileManager.default.removeItem(at: folder)
        try Data("not-a-directory".utf8).write(to: folder)
        store.chooseStarter("Squirtle")
        #expect(store.game.pokemon.isEmpty)
        #expect(store.connectionIssue != nil)
        #expect(store.game.money == 5_000)
        try FileManager.default.removeItem(at: folder)
        store.retryLocalSave()
        #expect(store.connectionIssue == nil)
        #expect(store.game.pokemon.isEmpty)
        #expect(store.game.money == 5_000)
        store.chooseStarter("Squirtle")
        #expect(store.game.active?.name == "Squirtle")
    }
    @Test func pendingMoveIsPreservedDuringBattleAndCanBeLearnedAfterwards() throws {
        let suite = "learning-battle-guard-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 9)
        game.establishTokenBaseline(0, resetsGrowth: false)
        _ = game.applyTokens(244_000, createsLocalEncounter: false)
        let id = try #require(game.activeID)
        let pending = try #require(game.active?.learning?.pending.first?.moveId)
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url,
            notificationTransport: LocalTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        #expect(store.canPresentMoveLearning)
        store.startGym(.boulder)
        #expect(store.game.battle != nil && !store.canPresentMoveLearning)
        let before = store.game
        store.chooseLearnedMove(pokemonID: id, moveID: pending, replacing: 0)
        #expect(store.game == before)
        store.forfeitGym()
        for _ in 0..<500 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
        #expect(store.game.battle == nil && store.canPresentMoveLearning)
        store.chooseLearnedMove(pokemonID: id, moveID: pending, replacing: 0)
        #expect(store.game.active?.moves.contains(where: { $0.moveId == pending }) == true)
        #expect(store.game.active?.learning?.pending.contains(where: { $0.moveId == pending }) == false)
        let saved = try #require(try LocalGameSaveStore(url: url).load())
        #expect(saved.snapshot.game == store.game)
    }

    @Test func failedLearningSaveKeepsPendingChoiceAndRetryCommitsOnce() throws {
        let suite = "learning-save-failure-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 9)
        game.establishTokenBaseline(0, resetsGrowth: false)
        _ = game.applyTokens(244_000, createsLocalEncounter: false)
        let id = try #require(game.activeID)
        let pending = try #require(game.active?.learning?.pending.first?.moveId)
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url,
            notificationTransport: LocalTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        let before = store.game
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        store.chooseLearnedMove(pokemonID: id, moveID: pending, replacing: 0)
        #expect(store.game == before && store.connectionIssue != nil)
        try FileManager.default.removeItem(at: url)
        store.retryLocalSave()
        store.chooseLearnedMove(pokemonID: id, moveID: pending, replacing: 0)
        #expect(store.game.active?.moves.filter { $0.moveId == pending }.count == 1)
        #expect(store.game.active?.learning?.pending.contains(where: { $0.moveId == pending }) == false)
        let committed = store.game
        store.chooseLearnedMove(pokemonID: id, moveID: pending, replacing: 0)
        #expect(store.game == committed && store.connectionIssue == nil)
    }

    @Test func buysAndUsesBothRevivalMedicinesThroughPersistedRuntime() async throws {
        let suite = "revival-runtime-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame()
        game.chooseLocalStarter("Charmander", seed: 9)
        var first = GamePokemon(species: "Pikachu", level: 20)
        var second = GamePokemon(species: "Bulbasaur", level: 25)
        first.hp = 0; second.hp = 0
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([try #require(game.active), first, second]))
        json["money"] = 10_000
        let url = folder.appendingPathComponent("game.json")
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url,
            notificationTransport: LocalTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        store.purchase(.revive, quantity: 1); store.purchase(.revivalHerb, quantity: 1)
        #expect(store.game.money == 5_700)
        await store.loadRecoveryOptions(for: .revive)
        #expect(store.recoveryOptions?.targets.first { $0.pokemonId == first.id }?.canUse == true)
        store.useItem(.revive, on: first.id, moveSlot: nil)
        #expect(store.game.pokemon[1].hp == first.maxHP / 2)
        #expect(store.game.inventory.quantity(of: .revive) == 0)
        // Reopening the same medicine starts without the last use's line, as the online path does
        // (0.3.7: a battle turn's line came back on the next battle's party screen).
        #expect(store.recoveryMessage != nil)
        await store.loadRecoveryOptions(for: .revive)
        #expect(store.recoveryMessage == nil)
        await store.loadRecoveryOptions(for: .revivalHerb)
        #expect(store.recoveryOptions?.targets.first { $0.pokemonId == first.id }?.canUse == false)
        #expect(store.recoveryOptions?.targets.first { $0.pokemonId == second.id }?.canUse == true)
        store.useItem(.revivalHerb, on: second.id, moveSlot: nil)
        #expect(store.game.pokemon[2].hp == second.maxHP)
        #expect(store.game.inventory.quantity(of: .revivalHerb) == 0)
        let saved = try #require(try LocalGameSaveStore(url: url).load())
        #expect(saved.snapshot.game == store.game)
    }

    /// spec 2026-11-23-offline-save-and-trade-protection: a save that is there but cannot be read is reported as
    /// such, is never offered a first Pokémon over it, and stays byte-for-byte as it was.
    @Test @MainActor
    func anUnreadableSaveIsKeptAndReportedInsteadOfStartingOver() async throws {
        let suite = "PokeAIlday.Local.Unreadable.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json"), backup = url.appendingPathExtension("backup")
        func makeStore() -> TokenUsageStore {
            TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(),
                reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        }
        let first = makeStore()
        #expect(!first.savedAdventureUnreadable && first.canChooseStarter)
        await first.prepareStarter("Charmander")
        let good = try Data(contentsOf: url)
        var damaged = good
        damaged[damaged.count - 20] ^= 0x01

        // No backup: nothing to fall back on.
        try damaged.write(to: url)
        try? FileManager.default.removeItem(at: backup)
        let blocked = makeStore()
        #expect(blocked.savedAdventureUnreadable && !blocked.canChooseStarter && blocked.game.pokemon.isEmpty)
        await blocked.prepareStarter("Squirtle")
        blocked.retryLocalSave()
        #expect(blocked.savedAdventureUnreadable && blocked.game.pokemon.isEmpty)
        // The app can still be updated from here (it may be the version that reads the file again), without writing.
        try await blocked.prepareForAppUpdate()
        #expect(try Data(contentsOf: url) == damaged && !FileManager.default.fileExists(atPath: backup.path))

        // The player puts a readable file back and checks again.
        try good.write(to: url)
        blocked.retryLocalSave()
        #expect(!blocked.savedAdventureUnreadable && blocked.game.active?.name == "Charmander")

        // A readable backup is used, and the damaged file does not overwrite it.
        try damaged.write(to: url)
        try good.write(to: backup)
        let recovered = makeStore()
        #expect(!recovered.savedAdventureUnreadable && recovered.game.active?.name == "Charmander")
        #expect(try Data(contentsOf: backup) == good)
    }
}

private final class LocalTestNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
