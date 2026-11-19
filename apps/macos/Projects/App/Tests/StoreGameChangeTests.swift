import Combine
import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

/// The app drives the login item and the pet size from `gameChanges`; it must behave like the old `$game`.
@MainActor
struct StoreGameChangeTests {
    @Test func gameChangesEmitsCurrentGameThenOnlyGameUpdates() throws {
        let suite = "game-changes-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let store = TokenUsageStore(defaults: defaults, localSaveURL: folder.appendingPathComponent("game.json"),
            notificationTransport: GameChangeTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        var received: [TrainerGame] = []
        let subscription = store.gameChanges.sink { received.append($0) }
        defer { subscription.cancel() }

        #expect(received.count == 1)
        #expect(received.first?.pokemon.isEmpty == true)

        store.chooseStarter("Bulbasaur")
        #expect(received.last?.pokemon.isEmpty == false)
        let afterStarter = received.count

        store.dismissConnectionIssue()
        #expect(received.count == afterStarter)
    }
}

private final class GameChangeTestNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
