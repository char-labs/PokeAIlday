import Foundation
import GameNotifications
import PetDomain
import Testing
@testable import TokenUsageTracking

/// Spec 2026-12-21-first-activity-guide-and-quit-analytics.
@MainActor
struct FirstActivityGuideTests {
    private func makeStore(_ suite: String, transport: GuideNoticeTransport, analytics: RecordingAnalytics? = nil) throws -> TokenUsageStore {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        return TokenUsageStore(defaults: defaults, localSaveURL: folder.appendingPathComponent("game.json"), notificationTransport: transport,
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")),
            analytics: analytics ?? RecordingAnalytics(), readDesktopSample: { .init(bundleID: nil, idleSeconds: 0, sessionActive: false) })
    }

    private func cleanUp(_ suite: String) {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent(suite))
    }

    @Test func theStarterSchedulesTwoNoticesThatTheFirstActivityGrowthRemoves() async throws {
        let suite = "first-activity-\(UUID())"
        defer { cleanUp(suite) }
        let transport = GuideNoticeTransport(permission: .allowed)
        let store = try makeStore(suite, transport: transport)

        await store.prepareStarter("Bulbasaur")
        await store.notificationTask?.value
        let starter = try #require(store.game.active)
        let guides = transport.notices.filter { $0.id.hasPrefix("first-activity-") }
        #expect(guides.map(\.id) == ["first-activity-30m", "first-activity-1d"])
        #expect(guides.map(\.after) == [1800, 86_400])
        #expect(guides.allSatisfy { $0.body.contains(PokemonDisplayName.name(of: starter)) })

        await store.applyAgentActivity(.init(isActive: true, confirmedTokens: 10_000), now: Date())
        await store.applyAgentActivity(.init(isActive: true, confirmedTokens: 20_000), now: Date().addingTimeInterval(60))
        #expect(try #require(store.game.active).progression.profile.experience > starter.progression.profile.experience)
        #expect(transport.removed == ["first-activity-30m", "first-activity-1d"])
    }

    @Test func withoutNotificationPermissionNothingIsScheduledOrRemoved() async throws {
        let suite = "first-activity-denied-\(UUID())"
        defer { cleanUp(suite) }
        let transport = GuideNoticeTransport(permission: .denied)
        let store = try makeStore(suite, transport: transport)

        await store.prepareStarter("Charmander")
        await store.notificationTask?.value
        await store.applyAgentActivity(.init(isActive: true, confirmedTokens: 10_000), now: Date())

        #expect(!transport.notices.contains { $0.id.hasPrefix("first-activity-") })
        #expect(transport.removed.isEmpty)
    }

    @Test func openingAGuideRecordsWhichOne() throws {
        let suite = "first-activity-open-\(UUID())"
        defer { cleanUp(suite) }
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, transport: GuideNoticeTransport(permission: .allowed), analytics: analytics)

        #expect(store.openFirstActivityNotice(id: "first-activity-1d"))
        #expect(!store.openFirstActivityNotice(id: "app-update"))
        #expect(analytics.events.last?.name == "activity_guide_opened")
        #expect(analytics.events.last?.properties == ["notice": .string("1d")])
    }

    @Test func agentFoldersAreReportedAsYesOrNo() throws {
        let suite = "agent-folders-\(UUID())"
        defer { cleanUp(suite) }
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let defaults = try #require(UserDefaults(suiteName: suite))
        #expect(TokenUsageStore.agentFolderProperties(home: home, defaults: defaults)
            == ["claudeCodeFound": .bool(false), "codexFound": .bool(false)])

        try FileManager.default.createDirectory(at: home.appending(path: ".codex/sessions"), withIntermediateDirectories: true)
        defaults.set(["claude": ["/Users/me/.claude-work"], "codex": []], forKey: "agentHomeFolders")
        #expect(TokenUsageStore.agentFolderProperties(home: home, defaults: defaults)
            == ["claudeCodeFound": .bool(true), "codexFound": .bool(true)])
    }
}

@MainActor
private final class GuideNoticeTransport: GameNotificationTransport {
    let granted: GameNotificationPermission
    var notices: [GameNotice] = []
    var removed: [String] = []
    init(permission: GameNotificationPermission) { granted = permission }
    func permission() async -> GameNotificationPermission { granted }
    func requestPermission() async throws -> Bool { granted == .allowed }
    func deliver(_ notice: GameNotice) async throws { notices.append(notice) }
    func remove(ids: [String]) { removed += ids }
}
