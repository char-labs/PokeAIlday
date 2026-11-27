import Foundation
import GameNotifications
import PetDomain
import Testing
@testable import TokenUsageTracking

@MainActor
struct LocalNotificationRuntimeTests {
    @Test func eighthSavedBadgeSchedulesRematchesAndOlderProgressCancelsThem() async throws {
        let suite = "rematch-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 1)
        for badge in GymBadge.allCases.dropLast() { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        try LocalGameSaveStore(url: url).save(game)
        let transport = RuntimeNoticeTransport()
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: transport)
        store.gameNotifications.switchAccount(TokenUsageStore.localOwner)
        await store.refreshNotificationPermission()
        await store.notificationTask?.value
        #expect(transport.notices.isEmpty)
        #expect(store.changeLocal { $0.applyGymBattleResult(.init(badge: .earth, outcome: .victory)) } == .saved)
        await store.notificationTask?.value
        #expect(transport.notices.filter { $0.weekly != nil }.count == 8)
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game.rematchUnlocked == true)
        store.game = game
        await store.notificationTask?.value
        #expect(Set(transport.removed) == Set(transport.notices.compactMap { $0.weekly == nil ? nil : $0.id }))
    }

    @Test(arguments: [0, 4]) func claudeDesktopTimePublishesAndPersistsARealEncounterWithoutGrowth(initialSeconds: Int) async throws {
        let suite = "desktop-encounter-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 8)
        game.applyDesktopEncounterActivity(seconds: initialSeconds)
        try LocalGameSaveStore(url: url).save(game)
        let transport = RuntimeNoticeTransport()
        let reader = LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex"))
        let analytics = RecordingAnalytics()
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: transport, reader: reader, analytics: analytics)
        let start = Date(timeIntervalSince1970: 1_000_000)
        let remaining = 300 - initialSeconds
        for second in stride(from: 0, to: remaining, by: 2) {
            await store.observeDesktopEncounterActivity(bundleID: "com.anthropic.claudefordesktop", idleSeconds: 0,
                sessionActive: true, now: start.addingTimeInterval(Double(second)))
            #expect(abs(store.encounterDisplayProgress - Double(second + initialSeconds) / 300) < 0.0001)
            if second == 2 { #expect(store.game.encounterProgress == game.encounterProgress) }
        }
        #expect(store.game.pendingEncounter == nil)
        await store.observeDesktopEncounterActivity(bundleID: "com.anthropic.claudefordesktop", idleSeconds: 0,
            sessionActive: true, now: start.addingTimeInterval(Double(remaining)))
        let encounter = try #require(store.game.pendingEncounter)
        #expect(store.encounterDisplayProgress == 1 && store.game.battle == nil)
        #expect(store.game.active?.progression.profile == game.active?.progression.profile)
        #expect(store.game.processedTokens == game.processedTokens && store.isAgentActive)
        await store.observeDesktopEncounterActivity(bundleID: "com.anthropic.claudefordesktop", idleSeconds: 0,
            sessionActive: true, now: start.addingTimeInterval(302))
        #expect(store.isAgentActive)
        await store.observeDesktopEncounterActivity(bundleID: "com.anthropic.claudefordesktop", idleSeconds: 60,
            sessionActive: true, now: start.addingTimeInterval(304))
        #expect(!store.isAgentActive)
        let restored = try LocalGameSaveStore(url: url).load()?.snapshot.game
        #expect(restored?.pendingEncounter?.pokemon.id == encounter.pokemon.id)
        for _ in 0..<100 {
            if !transport.notices.isEmpty { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(transport.notices.count == 1)
        store.recordDisplay(.encounter)
        store.recordDisplay(.encounter)
        async let first: Void = store.startBattle()
        async let duplicate: Void = store.startBattle()
        _ = await (first, duplicate)
        #expect(store.game.pendingEncounter == nil && store.game.battle?.wild.id == encounter.pokemon.id)
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == store.game)
        let encounters = analytics.events.map(\.name).filter { ["encounter_opened", "battle_started"].contains($0) }
        #expect(encounters == ["encounter_opened", "battle_started"])
    }

    @Test func desktopEncounterTimePausesForCliAndDoesNotCountLockedOrIdleIntervals() async throws {
        let suite = "desktop-encounter-paused-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 8)
        try LocalGameSaveStore(url: url).save(game)
        let reader = LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex"))
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: RuntimeNoticeTransport(), reader: reader)
        let start = Date(timeIntervalSince1970: 1_000_000)
        func sample(_ second: Int, idle: Double = 0, active: Bool = true, cli: Bool = false) async {
            await store.observeDesktopEncounterActivity(bundleID: "com.anthropic.claudefordesktop", idleSeconds: idle,
                sessionActive: active, cliObserved: cli, now: start.addingTimeInterval(Double(second)))
        }
        await sample(0); await sample(2); await sample(4, cli: true)
        for second in stride(from: 6, through: 124, by: 2) { await sample(second) }
        #expect(store.game.encounterXP == 0 && store.game.encounterProgressRemainder == 0)
        #expect(store.isAgentActive)
        for second in stride(from: 126, through: 134, by: 2) { await sample(second) }
        #expect(store.game.encounterXP == 13 && store.game.encounterProgressRemainder == 60)
        await sample(136, active: false); await sample(138, idle: 60); await sample(146)
        #expect(store.game.encounterXP == 13 && store.game.encounterProgressRemainder == 60)
        for second in stride(from: 150, through: 330, by: 2) {
            await store.observeDesktopEncounterActivity(bundleID: "dev.kdrag0n.MacVirt", idleSeconds: 90,
                sessionActive: true, claudeComputerUseActive: true, now: start.addingTimeInterval(Double(second)))
        }
        #expect(store.isAgentActive)
        #expect(store.game.encounterXP == 13 && store.game.pendingEncounter == nil)
        await store.observeDesktopEncounterActivity(bundleID: "dev.kdrag0n.MacVirt", idleSeconds: 90,
            sessionActive: false, claudeComputerUseActive: true, now: start.addingTimeInterval(332))
        #expect(!store.isAgentActive)
    }

    @Test(arguments: [false, true])
    func inFlightActivityPreservesForegroundChangesAndUpdateCheckpoints(checkpoint: Bool) async throws {
        let suite = "activity-save-race-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let disk = LocalGameSaveStore(url: folder.appendingPathComponent("game.json"))
        var initial = TrainerGame()
        initial.chooseLocalStarter("Squirtle", seed: 8, tokenBaseline: 0)
        try disk.save(initial)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: disk.url, notificationTransport: RuntimeNoticeTransport())
        let prepare = store.prepareLocalSave
        let (started, signal) = AsyncStream<Void>.makeStream()
        let proceed = DispatchSemaphore(value: 0)
        store.prepareLocalSave = { snapshot, destination in
            #expect(!Thread.isMainThread)
            let staged = try prepare(snapshot, destination)
            signal.yield()
            signal.finish()
            guard proceed.wait(timeout: .now() + 5) == .success else { throw CocoaError(.userCancelled) }
            return staged
        }
        let activity = AgentActivityObservation(isActive: true, confirmedTokens: 10_000)
        let task = Task {
            defer { signal.finish() }
            await store.applyAgentActivity(activity)
        }
        for await _ in started { break }
        // The main actor can service a player action while all disk preparation is suspended.
        #expect(store.hasPendingLocalSave && store.game.processedTokens == initial.processedTokens)
        if checkpoint {
            let update = Task { try await store.prepareForAppUpdate() }
            while !store.preparingAppUpdate { await Task.yield() }
            proceed.signal()
            await task.value
            try await update.value
            #expect(store.appliedAgentTokens == 10_000)
            #expect(try disk.load()?.snapshot.game.processedTokens == 10_000)
            return
        }
        let foreground = store.changeLocal { $0.registerAnalyticsMilestone(key: "foreground-action") }
        #expect(foreground == .saved)
        let newer = store.game
        proceed.signal()
        await task.value
        #expect(!store.hasPendingLocalSave && store.game == newer && store.appliedAgentTokens == 0)
        #expect(try disk.load()?.snapshot.game == newer)
        store.prepareLocalSave = prepare
        await store.applyAgentActivity(activity)
        await store.applyAgentActivity(activity)
        #expect(store.game.processedTokens == 10_000 && store.appliedAgentTokens == 10_000)
        #expect(store.game.analyticsMilestoneID(key: "foreground-action") != nil)
        #expect(try disk.load()?.snapshot.game == store.game)
    }

    @Test func startupRetiresOldEncountersAndBattleStartClearsTheCurrentNotice() async throws {
        let suite = "notification-runtime-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame(); game.chooseStarter("Bulbasaur")
        game.establishTokenBaseline(0, resetsGrowth: false)
        _ = game.applyTokens(7_500)
        let current = try #require(game.pendingEncounter?.pokemon.id)
        let transport = RuntimeNoticeTransport()
        let owner = UUID(uuidString: "DA6F4234-13BC-4F97-BC47-301001000001")!
        let previous = GameNotificationCoordinator(transport: transport, defaults: defaults)
        await previous.encounter(id: UUID(), accountId: owner)
        await previous.encounter(id: current, accountId: owner)
        let oldID = transport.notices[0].id, currentID = transport.notices[1].id
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: transport,
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        store.start()
        for _ in 0..<100 {
            if transport.removed.contains(oldID) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(transport.removed.contains(oldID))
        #expect(!transport.removed.contains(currentID))
        #expect(transport.notices.count == 2)
        #expect(store.game.pendingEncounter?.pokemon.id == current)
        await store.startBattle()
        for _ in 0..<100 {
            if transport.removed.contains(currentID) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(store.game.battle != nil && store.game.pendingEncounter == nil)
        #expect(transport.removed.contains(currentID))
        #expect(transport.notices.count == 2)
    }
}

@MainActor
private final class RuntimeNoticeTransport: GameNotificationTransport {
    var notices: [GameNotice] = []
    var removed: [String] = []
    func permission() async -> GameNotificationPermission { .allowed }
    func requestPermission() async throws -> Bool { true }
    func deliver(_ notice: GameNotice) async throws { notices.append(notice) }
    func remove(ids: [String]) { removed += ids }
}
