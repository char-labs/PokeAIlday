import Foundation
import GameNotifications
import PetDomain
import PetPresentation
import Testing
@testable import TokenUsageTracking

@MainActor
final class RecordingAnalytics: AnalyticsRecorder {
    private(set) var identified: [AnalyticsProfile] = []
    private(set) var events: [AnalyticsEvent] = []
    private(set) var flushSizes: [Int] = []
    func flush(completion: @escaping @Sendable () -> Void) {
        flushSizes.append(events.count)
        completion()
    }
    func identify(_ profile: AnalyticsProfile) { identified.append(profile) }
    func record(_ event: AnalyticsEvent) { events.append(event) }
}

@MainActor
struct AnalyticsRuntimeTests {
    @Test func onlySwitchingIdentifiedProfilesResetsTheDeviceBeforeIdentify() {
        var calls: [String] = []
        var identity = AnalyticsIdentity(userID: nil)
        identity.select("first", reset: { calls.append("reset") }, identify: { id, _ in calls.append(id) })
        var relaunched = AnalyticsIdentity(userID: identity.userID)
        for id in ["first", "second", "second", "first"] {
            relaunched.select(id, reset: { calls.append("reset") }, identify: { id, _ in calls.append(id) })
        }
        #expect(calls == ["first", "first", "reset", "second", "second", "reset", "first"])
    }

    @Test(arguments: [nil, "first", "other"] as [String?])
    func productionDeviceMigrationRunsOnceOnExistingInstalls(previous: String?) throws {
        let suite = "identity-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var calls: [String] = []
        var finish: (() -> Void)?
        var identity = AnalyticsIdentity(userID: previous, productionDefaults: defaults)
        identity.select("first", reset: { calls.append("reset") }) { id, completion in
            calls.append(id)
            finish = completion
        }
        let expected = previous == nil ? ["first"] : ["reset", "first"]
        #expect(calls == expected)
        // Repeated selection can arrive before the asynchronous SDK callback.
        identity.select("first", reset: { calls.append("reset") }) { id, _ in calls.append(id) }
        let complete = try #require(finish)
        complete()
        var relaunched = AnalyticsIdentity(userID: "first", productionDefaults: defaults)
        relaunched.select("first", reset: { calls.append("reset") }) { id, _ in calls.append(id) }
        relaunched.select("second", reset: { calls.append("reset") }) { id, _ in calls.append(id) }
        #expect(calls == expected + ["first", "first", "reset", "second"])
    }

    @Test func interruptedDeviceMigrationRetriesAndQAStaysSeparate() throws {
        let suite = "identity-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var resets = 0
        for store in [nil, defaults, defaults] {
            var identity = AnalyticsIdentity(userID: "first", productionDefaults: store)
            identity.select("first", reset: { resets += 1 }) { _, completion in
                #expect((completion == nil) == (store == nil))
            }
        }
        #expect(resets == 2)
    }

    @Test func stoneEvolutionDoesNotSpendTheItemUntilTheSaveSucceeds() throws {
        let suite = "evolution-stone-save-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let eevee = GamePokemon(species: "Eevee", level: 20)
        var fixture = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(TrainerGame())) as? [String: Any])
        fixture["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([eevee]))
        fixture["activeID"] = eevee.id.uuidString
        fixture["inventory"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Inventory(stacks: [.waterStone: 1])))
        let initial = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: fixture))
        let save = LocalGameSaveStore(url: url, cipher: LocalSaveKey.cipher)
        try save.save(initial)
        let store = try makeStore(suite, url: url, analytics: RecordingAnalytics())
        let parked = folder.appendingPathComponent("parked.json")
        try FileManager.default.moveItem(at: url, to: parked)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        #expect(!store.useEvolutionStone(.waterStone, pokemonID: eevee.id, expecting: 134))
        #expect(store.game.active?.name == "Eevee")
        #expect(store.game.inventory.quantity(of: .waterStone) == 1)

        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: parked, to: url)
        #expect(store.useEvolutionStone(.waterStone, pokemonID: eevee.id, expecting: 134))
        let persisted = try #require(save.load()?.snapshot.game)
        #expect(persisted.active?.name == "Vaporeon")
        #expect(persisted.active?.serverStats?.dexNumber == 134)
        #expect(persisted.inventory.quantity(of: .waterStone) == 0)
    }

    private func makeStore(_ suite: String, url: URL, analytics: RecordingAnalytics, isQARun: Bool = false, webID: UUID? = nil) throws -> TokenUsageStore {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = url.deletingLastPathComponent()
        return TokenUsageStore(defaults: defaults, localSaveURL: url,
            notificationTransport: AnalyticsTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")),
            analytics: analytics, firstLaunchAnalyticsID: webID, isQARun: isQARun, readDesktopSample: { .init(bundleID: nil, idleSeconds: 0, sessionActive: false) })
    }

    private func bossClearFixture(_ cleared: [SpecialTrainer], badges: Int = 0, battle: BattleState? = nil) throws -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        fields["defeatedSpecialTrainers"] = cleared.map(\.rawValue)
        fields["earnedGymBadges"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            GymBadge.allCases.prefix(badges).map { EarnedGymBadge(badge: $0, earnedAt: .distantPast) }))
        if let battle {
            var player = GamePokemon(species: "Bulbasaur", level: 31)
            player.moves = [.init(name: "Swift", power: 10000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
            fields["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
            fields["activeID"] = player.id.uuidString
            fields["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    @Test func existingBossClearsAreReportedOncePerSave() throws {
        let suite = "analytics-boss-backfill-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let save = LocalGameSaveStore(url: url, cipher: LocalSaveKey.cipher)
        try save.save(bossClearFixture([.green, .red]))

        let qa = RecordingAnalytics(), first = RecordingAnalytics()
        let reopened = RecordingAnalytics(), differentSave = RecordingAnalytics()
        _ = try makeStore(suite, url: url, analytics: qa, isQARun: true)
        let firstStore = try makeStore(suite, url: url, analytics: first)
        _ = try makeStore(suite, url: url, analytics: reopened)
        let anotherURL = folder.appendingPathComponent("another.json")
        try LocalGameSaveStore(url: anotherURL, cipher: LocalSaveKey.cipher).save(bossClearFixture([.green]))
        let anotherStore = try makeStore(suite, url: anotherURL, analytics: differentSave)

        #expect(first.identified.first?.id == firstStore.game.analyticsProfile?.id)
        #expect(qa.events.filter { $0.name == "boss_cleared" }.count == 2)
        #expect(first.events.filter { $0.name == "boss_cleared" }.map(\.properties) == [
            ["boss": .string("green"), "backfilled": .bool(true)],
            ["boss": .string("red"), "backfilled": .bool(true)],
        ])
        #expect(!reopened.events.contains { $0.name == "boss_cleared" })
        #expect(anotherStore.game.analyticsProfile?.id != firstStore.game.analyticsProfile?.id)
        #expect(differentSave.events.filter { $0.name == "boss_cleared" }.map(\.properties) == [
            ["boss": .string("green"), "backfilled": .bool(true)],
        ])
    }

    @Test func aBossClearIsReportedOnlyAfterTheWinningSaveSucceeds() throws {
        let suite = "analytics-boss-win-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let save = LocalGameSaveStore(url: url, cipher: LocalSaveKey.cipher)
        var opponent = GamePokemon(species: "Blastoise", level: 31)
        opponent.hp = 1
        opponent.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1
        battle.gym = GymChallenge(gymId: SpecialTrainer.red.rawValue, remainingOpponents: [], opponentCount: 6)
        try save.save(bossClearFixture([.green], battle: battle))
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: url, analytics: analytics)
        let parked = folder.appendingPathComponent("parked.json")
        try FileManager.default.moveItem(at: url, to: parked)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        store.useMove(at: 0)
        #expect(!store.game.hasDefeated(.red))
        #expect(!analytics.events.contains { $0.name == "boss_cleared" && $0.properties["boss"] == .string("red") })

        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: parked, to: url)
        store.useMove(at: 0)
        #expect(try save.load()?.snapshot.game.hasDefeated(.red) == true)
        #expect(analytics.events.filter { $0.name == "boss_cleared" && $0.properties["boss"] == .string("red") }.map(\.properties) == [
            ["boss": .string("red"), "backfilled": .bool(false)],
        ])
    }

    /// Spec 2026-12-09-gym-badge-analytics: earned badges are reported once per save, a new one only after its save.
    @Test func gymBadgesAreBackfilledOnceAndANewBadgeAfterItsSave() throws {
        let suite = "analytics-gym-badge-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let save = LocalGameSaveStore(url: url, cipher: LocalSaveKey.cipher)
        var opponent = GamePokemon(species: "Rhydon", level: 50)
        opponent.hp = 1
        opponent.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1
        battle.gym = GymChallenge(gymId: GymBadge.earth.rawValue, remainingOpponents: [], opponentCount: 5)
        try save.save(bossClearFixture([], badges: 7, battle: battle))

        let first = RecordingAnalytics(), reopened = RecordingAnalytics()
        _ = try makeStore(suite, url: url, analytics: first)
        let store = try makeStore(suite, url: url, analytics: reopened)
        #expect(first.events.filter { $0.name == "gym_badge_earned" }.map(\.properties) == GymBadge.allCases.prefix(7).map {
            ["badge": .string($0.rawValue), "backfilled": .bool(true)]
        })
        #expect(!reopened.events.contains { $0.name == "gym_badge_earned" })

        let parked = folder.appendingPathComponent("parked.json")
        try FileManager.default.moveItem(at: url, to: parked)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        store.useMove(at: 0)
        #expect(!reopened.events.contains { $0.name == "gym_badge_earned" })

        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: parked, to: url)
        store.useMove(at: 0)
        #expect(try save.load()?.snapshot.game.gymBadgeTier == 8)
        #expect(reopened.events.filter { $0.name == "gym_badge_earned" }.map(\.properties) == [
            ["badge": .string("earth"), "backfilled": .bool(false)],
        ])
    }

    /// Spec 2026-12-03-lounge-setting: turning the Lounge off records the new value only.
    @Test func turningTheLoungeOffRecordsTheChoice() throws {
        let suite = "analytics-lounge-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: folder.appendingPathComponent("game.json"), analytics: analytics)
        store.recordLoungeChoice(enabled: false)
        let event = try #require(analytics.events.last)
        #expect(event.name == "lounge_setting_changed")
        #expect(event.properties == ["enabled": .bool(false)])
    }

    /// Spec 2026-12-17-pet-menu-discoverability: a pet control records only which item and from where.
    @Test func petMenuItemsRecordTheItemAndThePath() throws {
        let suite = "analytics-pet-menu-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: folder.appendingPathComponent("game.json"), analytics: analytics)
        store.recordPetMenu(item: "pin", from: "menuBar")
        let event = try #require(analytics.events.last)
        #expect(event.name == "pet_menu_used")
        #expect(event.properties == ["item": .string("pin"), "from": .string("menuBar")])
        #expect(AnalyticsValueLabel.korean(property: "from", value: "menuBar") == "메뉴 막대")
    }

    /// Spec 2026-12-17-pet-settings-analytics: every event carries the pet's size and switches as they are now.
    @Test func everyEventCarriesTheCurrentPetSettings() throws {
        let suite = "analytics-pet-settings-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(AnalyticsEvent.petSettings(in: defaults) == [
            "petScalePercent": .int(100), "petPinned": .bool(true), "petMini": .bool(false),
            "petShowsName": .bool(true), "petShowsExperience": .bool(true), "githubPetStatus": .string("none"),
        ])
        defaults.set(1.75, forKey: PetDisplayPreferences.petScaleKey)
        defaults.set(true, forKey: PetDisplayPreferences.walkingKey)
        defaults.set(true, forKey: PetDisplayPreferences.miniPetKey)
        defaults.set(false, forKey: PetDisplayPreferences.showsNameKey)
        #expect(AnalyticsEvent.petSettings(in: defaults) == [
            "petScalePercent": .int(175), "petPinned": .bool(false), "petMini": .bool(true),
            "petShowsName": .bool(false), "petShowsExperience": .bool(true), "githubPetStatus": .string("none"),
        ])
    }

    /// Spec 2026-12-11-lounge-usage-analytics: an entry carries nothing, a facility only its name.
    @Test func loungeVisitsAndFacilitiesRecordTheirNames() throws {
        let suite = "analytics-lounge-use-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: folder.appendingPathComponent("game.json"), analytics: analytics)
        store.recordLoungeVisit()
        store.recordLoungeFacility("heal")
        let events = analytics.events.suffix(2)
        #expect(events.map(\.name) == ["lounge_entered", "lounge_facility_used"])
        #expect(events.map(\.properties) == [[:], ["facility": .string("heal")]])
        #expect(AnalyticsValueLabel.korean(property: "facility", value: "exchange") == "BP 교환소")
    }

    /// Spec 2026-12-16-battle-hp-display-mismatch-analytics: HP numbers and the screen only; no battle, no battle kind.
    @Test func battleHPDisplayMismatchRecordsNumbersOnly() throws {
        let suite = "analytics-hp-mismatch-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: folder.appendingPathComponent("game.json"), analytics: analytics)
        store.recordBattleHPDisplayMismatch(shownHP: 20, startHP: 10, maxHP: 20, shownFrom: "entrance")
        let event = try #require(analytics.events.last)
        #expect(event.name == "battle_hp_display_mismatch")
        #expect(event.properties == ["shownHP": .int(20), "startHP": .int(10), "maxHP": .int(20), "shownFrom": .string("entrance")])
        #expect(AnalyticsValueLabel.korean(property: "shownFrom", value: "idle") == "명령 대기")
    }

    @Test func anEvolutionLaterUsesTheWindowThatUnlockedIt() async throws {
        let suite = "analytics-window-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: url, analytics: analytics)
        await store.prepareStarter("Bulbasaur")
        let start = Date().addingTimeInterval(-90 * 60)
        await store.applyAgentActivity(.init(isActive: true, confirmedTokens: 10_000), now: start)
        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 5_000_000), now: start.addingTimeInterval(600))
        let starter = try #require(store.game.active)
        #expect(starter.progression.pendingEvolution != nil)
        #expect(!analytics.events.contains { $0.name == "token_growth_evolution" })

        let second = RecordingAnalytics()
        let restored = try makeStore(suite, url: url, analytics: second)
        await restored.applyAgentActivity(.init(isActive: false, confirmedTokens: 0), now: start.addingTimeInterval(25 * 60 - 1))
        #expect(!second.events.contains { $0.name == "token_growth_window" })
        await restored.applyAgentActivity(.init(isActive: false, confirmedTokens: 0), now: start.addingTimeInterval(25 * 60))
        #expect(second.events.first { $0.name == "token_growth_window" }?.properties["xpGained"] ==
            .int(starter.progression.profile.experience - 500))
        #expect(second.events.first { $0.name == "token_growth_window" }?.properties["durationBucket"] == .string("5m_to_15m"))

        // A newer window must not replace the one that actually unlocked evolution.
        await restored.applyAgentActivity(.init(isActive: true, confirmedTokens: 10_000), now: start.addingTimeInterval(45 * 60))
        await restored.applyAgentActivity(.init(isActive: false, confirmedTokens: 10_000), now: start.addingTimeInterval(65 * 60))
        restored.acceptPendingEvolution(of: starter.id)
        let windows = second.events.filter { $0.name == "token_growth_window" }
        #expect(windows.count == 2)
        #expect(windows.last?.properties["durationBucket"] == .string("single_sample"))
        #expect(windows.first?.properties["tokenUsageBucket"] == .string("500000_or_more"))
        #expect(windows.first?.properties["unlockedEvolution"] == .bool(true))
        #expect(windows.last?.properties["unlockedEvolution"] == .bool(false))
        #expect(Set(windows.first?.properties.keys.map { $0 } ?? []) ==
            ["growthWindowId", "speciesId", "startingLevel", "durationBucket", "tokenUsageBucket", "xpGained", "unlockedEvolution"])
        let outcome = second.events.first { $0.name == "token_growth_evolution" }
        #expect(outcome?.properties["growthWindowId"] == windows.first?.properties["growthWindowId"])
        #expect(outcome?.properties["toSpeciesId"] == .int(2))
        #expect(outcome?.properties["durationBucket"] == .string("1h_to_3h"))
    }

    @Test func uninterruptedGrowthStartsANewWindowAtThreeHours() async throws {
        let suite = "analytics-window-limit-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: folder.appendingPathComponent("game.json"), analytics: analytics)
        await store.prepareStarter("Charmander")
        let start = Date()
        for index in 0..<15 {
            await store.applyAgentActivity(.init(isActive: true, confirmedTokens: (index + 1) * 1_000),
                now: start.addingTimeInterval(Double(index * 12 * 60)))
        }
        #expect(!analytics.events.contains { $0.name == "token_growth_window" })
        await store.applyAgentActivity(.init(isActive: true, confirmedTokens: 16_000), now: start.addingTimeInterval(10_800))
        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 16_000), now: start.addingTimeInterval(11_700))
        let windows = analytics.events.filter { $0.name == "token_growth_window" }
        #expect(windows.map { $0.properties["xpGained"] } == [.int(27), .int(1)])  // local tokens grow 1.8× as fast
        #expect(windows.map { $0.properties["durationBucket"] } == [.string("1h_to_3h"), .string("single_sample")])
    }

    @Test(arguments: [true, false])
    func cancelledOrExpiredEvolutionDoesNotLinkToGrowth(cancelled: Bool) async throws {
        let suite = "analytics-window-no-evolution-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: folder.appendingPathComponent("game.json"), analytics: analytics)
        await store.prepareStarter("Bulbasaur")
        let observedAt = Date().addingTimeInterval(cancelled ? -300 : -90_000)
        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 5_000_000), now: observedAt)
        let id = try #require(store.game.active?.id)
        #expect(store.game.active?.progression.pendingEvolution != nil)
        if cancelled {
            store.cancelPendingEvolution(of: id)
            var game = store.game
            #expect(game.finishTokenGrowthEvolution(for: id, from: 1, to: 2, at: Date()).link == nil)
        } else {
            store.acceptPendingEvolution(of: id)
            #expect(store.game.active?.name == "Ivysaur")
        }
        #expect(!analytics.events.contains { $0.name == "token_growth_evolution" })
    }

    @Test func dailyTokenGrowthIsSavedAndReportedOnceAfterKoreanMidnight() async throws {
        let suite = "analytics-daily-(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let first = RecordingAnalytics()
        let store = try makeStore(suite, url: url, analytics: first)
        let midnight = try #require(ISO8601DateFormatter().date(from: "2026-11-23T15:00:00Z"))
        await store.prepareStarter("Bulbasaur")
        await store.applyAgentActivity(.init(isActive: true, confirmedTokens: 10_000), now: midnight.addingTimeInterval(-2))
        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 16_500), now: midnight.addingTimeInterval(-1))
        #expect(!first.events.contains { $0.name == "token_growth_daily" })

        let second = RecordingAnalytics()
        let restored = try makeStore(suite, url: url, analytics: second)
        await restored.applyAgentActivity(.init(isActive: false, confirmedTokens: 0), now: midnight)
        await restored.applyAgentActivity(.init(isActive: false, confirmedTokens: 1), now: midnight.addingTimeInterval(1))
        await restored.applyAgentActivity(.init(isActive: false, confirmedTokens: 1), now: midnight.addingTimeInterval(86_400))
        let summaries = second.events.filter { $0.name == "token_growth_daily" }
        #expect(summaries.map(\.properties) == [
            ["growthDay": .string("2026-11-23"), "speciesId": .int(1), "startingLevel": .int(5),
             "tokenUsageBucket": .string("10000_to_39999"), "xpGained": .int(29)],
            ["growthDay": .string("2026-11-24"), "speciesId": .int(1), "startingLevel": .int(5),
             "tokenUsageBucket": .string("under_10000"), "xpGained": .int(0)],
        ])
        #expect(summaries.first?.occurredAt == midnight.addingTimeInterval(-1))

        let third = RecordingAnalytics()
        let relaunched = try makeStore(suite, url: url, analytics: third)
        await relaunched.applyAgentActivity(.init(isActive: false, confirmedTokens: 0), now: midnight.addingTimeInterval(86_401))
        #expect(!third.events.contains { $0.name == "token_growth_daily" })
    }

    @Test func dailyTokenGrowthRetriesWithoutCountingFailedWrites() async throws {
        let suite = "analytics-daily-retry-(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: url, analytics: analytics)
        let midnight = try #require(ISO8601DateFormatter().date(from: "2026-11-23T15:00:00Z"))
        await store.prepareStarter("Charmander")
        await store.applyAgentActivity(.init(isActive: true, confirmedTokens: 4_000), now: midnight.addingTimeInterval(-10))

        let savedURL = folder.appendingPathComponent("parked.json")
        try FileManager.default.moveItem(at: url, to: savedURL)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        await store.applyAgentActivity(.init(isActive: true, confirmedTokens: 10_000), now: midnight.addingTimeInterval(-6))
        #expect(store.game.active?.progression.profile.experience == 507)
        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 10_000), now: midnight)
        #expect(!analytics.events.contains { $0.name == "token_growth_daily" })

        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: savedURL, to: url)
        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 10_000), now: midnight.addingTimeInterval(3))
        let prior = try #require(analytics.events.first { $0.name == "token_growth_daily" })
        #expect(prior.properties["xpGained"] == .int(7))
        #expect(prior.properties["speciesId"] == .int(4))
        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 10_000), now: midnight.addingTimeInterval(86_400))
        #expect(analytics.events.filter { $0.name == "token_growth_daily" }.map { $0.properties["xpGained"] } == [.int(7), .int(11)])
    }

    @Test func dailyGrowthSeparatesTheTwoPokemonThatReceivedTokens() async throws {
        let suite = "analytics-daily-party-(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1, tokenBaseline: 0)
        var secondStarter = TrainerGame()
        secondStarter.chooseLocalStarter("Squirtle", seed: 2, tokenBaseline: 0)
        let second = try #require(secondStarter.active)
        var save = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        save["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(game.pokemon + [second]))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: save))
        try LocalGameSaveStore(url: url, cipher: LocalSaveKey.cipher).save(game)
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: url, analytics: analytics)
        let midnight = try #require(ISO8601DateFormatter().date(from: "2026-11-23T15:00:00Z"))

        await store.applyAgentActivity(.init(isActive: true, confirmedTokens: 10_000), now: midnight.addingTimeInterval(-2))
        store.changeLocal({ $0.chooseActive(second.id) }, command: "chooseActive")
        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 50_000), now: midnight.addingTimeInterval(-1))
        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 50_000), now: midnight)

        let summaries = analytics.events.filter { $0.name == "token_growth_daily" }
        #expect(summaries.map { $0.properties["speciesId"] } == [.int(1), .int(7)])
        #expect(summaries.map { $0.properties["xpGained"] } == [.int(18), .int(72)])
        #expect(summaries.map { $0.properties["tokenUsageBucket"] } == [.string("10000_to_39999"), .string("40000_to_99999")])
    }

    @Test func deviceMigrationPreservesTheSavedAdventureAndBackup() throws {
        let suite = "identity-save-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let save = LocalGameSaveStore(url: folder.appendingPathComponent("game.json"), cipher: LocalSaveKey.cipher)
        var game = TrainerGame()
        let id = UUID()
        _ = game.assignAnalyticsProfileIfNeeded(id: id)
        game.chooseLocalStarter("Bulbasaur", seed: 1, tokenBaseline: 0)
        try save.save(game)
        _ = game.applyTokens(5_000_000)
        try save.save(game)
        let primary = try Data(contentsOf: save.url)
        let backup = try Data(contentsOf: save.backupURL)
        let snapshot = try save.decode(primary)

        var resets = 0
        for _ in 0..<2 {
            let recorder = RecordingAnalytics()
            _ = try makeStore(suite, url: save.url, analytics: recorder)
            let profile = try #require(recorder.identified.first)
            #expect(profile.id == id)
            var identity = AnalyticsIdentity(userID: id.uuidString, productionDefaults: defaults)
            identity.select(profile.id.uuidString, reset: { resets += 1 }) { _, finish in finish?() }
            #expect(try Data(contentsOf: save.url) == primary)
            #expect(try Data(contentsOf: save.backupURL) == backup)
            #expect(try save.load()?.snapshot == snapshot)
        }
        #expect(resets == 1)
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

    @Test func firstUIIsRecordedOncePerProfileAcrossRestarts() throws {
        let suite = "analytics-first-ui-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let first = RecordingAnalytics()
        let second = RecordingAnalytics()

        let unopened = RecordingAnalytics()
        _ = try makeStore(suite, url: url, analytics: unopened, webID: UUID())
        #expect(unopened.events.first?.properties["webLinked"] == .bool(true))
        #expect(unopened.events.first?.properties["firstUIPending"] == .bool(true))
        let store = try makeStore(suite, url: url, analytics: first)
        store.recordDisplay(.panel(.status, byUser: false))
        store.recordDisplay(.panel(.status, byUser: true))
        try makeStore(suite, url: url, analytics: second).recordDisplay(.panel(.status, byUser: true))

        #expect(first.events.map(\.name) == ["startup_result", "app_first_ui_opened", "meaningful_action"])
        #expect(first.events.first?.properties["webLinked"] == nil)
        #expect(first.events.first?.properties["firstUIPending"] == .bool(true))
        #expect(second.events.first?.properties["firstUIPending"] == .bool(false))
        #expect(first.events[2].properties["actionKind"] == .string("panel"))
        #expect(second.events.map(\.name) == ["startup_result", "meaningful_action"])
    }

    @Test func crashDeliveryFlushesAfterRecordingTheBatch() throws {
        let suite = "analytics-crashes-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: folder.appendingPathComponent("game.json"), analytics: analytics)
        let start = analytics.events.count
        store.recordCrashDiagnostics([])
        #expect(analytics.flushSizes.isEmpty)
        store.recordCrashDiagnostics([AnalyticsEvent(name: "app_crashed"), AnalyticsEvent(name: "app_crashed")])
        #expect(analytics.events.dropFirst(start).map(\.name) == ["app_crashed", "app_crashed"])
        #expect(analytics.flushSizes == [start + 2])
    }

    @Test func repeatedTrainerRunRestrictionIsNotABattleFailure() async throws {
        let suite = "analytics-run-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: folder.appendingPathComponent("game.json"), analytics: analytics)
        await store.prepareStarter("Bulbasaur")
        store.startGym(.boulder)
        while !store.localBattleSteps.isEmpty { store.advanceLocalBattleDialogue() }
        try #require(store.game.battle?.gym != nil)
        store.runAway()
        store.runAway()
        #expect(store.game.message == TrainerGame.noRunningFromTrainerMessage)
        #expect(store.game.battle != nil)
        #expect(!analytics.events.contains { $0.name == "battle_blocked" })
    }

    @Test func rejectedBattleCommandIsRecordedAsBlocked() async throws {
        let suite = "analytics-battle-blocked-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let analytics = RecordingAnalytics()
        let store = try makeStore(suite, url: folder.appendingPathComponent("game.json"), analytics: analytics)
        await store.prepareStarter("Bulbasaur")
        store.startGym(.boulder)
        while !store.localBattleSteps.isEmpty { store.advanceLocalBattleDialogue() }
        let active = try #require(store.game.active)
        #expect(store.game.battle != nil)

        // Switching to the Pokémon already in battle is rejected by the domain without changing the game.
        store.switchGym(to: active.id)

        let blocked = try #require(analytics.events.last)
        #expect(blocked.name == "battle_blocked")
        #expect(blocked.properties["reason"] == .string("rejected"))
        #expect(blocked.properties["command"] == .string("switchGym"))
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
