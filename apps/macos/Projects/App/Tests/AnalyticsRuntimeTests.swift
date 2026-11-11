import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

@MainActor
final class RecordingAnalytics: AnalyticsRecorder {
    private(set) var identified: [AnalyticsProfile] = []
    private(set) var events: [AnalyticsEvent] = []
    func identify(_ profile: AnalyticsProfile) { identified.append(profile) }
    func record(_ event: AnalyticsEvent) { events.append(event) }
}

@MainActor
struct AnalyticsRuntimeTests {
    private func makeStore(_ suite: String, url: URL, analytics: RecordingAnalytics) throws -> TokenUsageStore {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = url.deletingLastPathComponent()
        return TokenUsageStore(defaults: defaults, localSaveURL: url,
            notificationTransport: AnalyticsTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")),
            analytics: analytics)
    }

    @Test func firstLaunchPersistsOneProfileAcrossRestarts() throws {
        let suite = "analytics-profile-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let first = RecordingAnalytics()
        let second = RecordingAnalytics()

        _ = try makeStore(suite, url: url, analytics: first)
        _ = try makeStore(suite, url: url, analytics: second)

        let profile = try #require(first.identified.first)
        #expect(profile.origin == .newAdventure)
        #expect(second.identified == [profile])
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game.analyticsProfile == profile)
    }

    @Test func starterSelectionIsRecordedOnlyAfterTheSaveSucceeds() async throws {
        let suite = "analytics-starter-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: url, analytics: analytics)

        await store.prepareStarter("Charmander")
        await store.prepareStarter("Squirtle")

        #expect(analytics.events.map(\.name) == ["startup_result", "starter_selected"])
        #expect(analytics.events.first?.properties["result"] == .string("ok"))
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game.active?.name == "Charmander")
    }

    @Test func failedSaveRecordsOnlyTheSaveFailure() async throws {
        let suite = "analytics-failed-save-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: url, analytics: analytics)
        // Replacing the save file with a directory makes the next atomic write fail.
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        await store.prepareStarter("Bulbasaur")

        #expect(store.game.pokemon.isEmpty)
        // Only the failure itself is reported; no game event is published for the unsaved change.
        #expect(analytics.events.map(\.name) == ["startup_result", "save_result"])
        #expect(analytics.events.last?.properties["result"] == .string("writeFailed"))
    }
}

private final class AnalyticsTestNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
