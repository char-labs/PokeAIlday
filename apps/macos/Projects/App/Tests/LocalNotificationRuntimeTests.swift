import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

@MainActor
struct LocalNotificationRuntimeTests {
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
        store.startBattle()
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
