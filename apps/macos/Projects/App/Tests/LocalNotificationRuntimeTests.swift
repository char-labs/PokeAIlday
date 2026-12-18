import AppKit
import Foundation
import SwiftUI
import GameNotifications
import PetDomain
import PetPresentation
import Testing
@testable import TokenUsageTracking

@MainActor
struct LocalNotificationRuntimeTests {
    /// Two independent local profiles use the real Bonjour services. Only delivery and the OS click are simulated.
    @Test(.serialized, arguments: [false, true], [false, true])
    func nearbyNotificationTargetsThePendingRequest(battle: Bool, alreadyMounted: Bool) async throws {
        let suite = "nearby-runtime-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            for name in ["Guest", "Host"] { UserDefaults.standard.removePersistentDomain(forName: suite + name) }
            try? FileManager.default.removeItem(at: folder)
        }
        func player(_ name: String, transport: RuntimeNoticeTransport) throws -> TokenUsageStore {
            let defaults = try #require(UserDefaults(suiteName: suite + name))
            let url = folder.appendingPathComponent(name).appendingPathComponent("game.json")
            var game = TrainerGame()
            game.setTrainer(name: name, appearance: .male)
            game.chooseLocalStarter("Squirtle", seed: 8)
            try LocalGameSaveStore(url: url).save(game)
            let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: transport,
                reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")),
                readDesktopSample: { .init(bundleID: nil, idleSeconds: 600, sessionActive: true, claudeComputerUseActive: false) })
            store.start()
            store.setNearbyVisible(true)
            return store
        }
        func wait(_ condition: () -> Bool) async throws -> Bool {
            for _ in 0..<200 {
                if condition() { return true }
                try await Task.sleep(for: .milliseconds(50))
            }
            return condition()
        }
        let transport = RuntimeNoticeTransport()
        let host = try player("Host", transport: transport)
        let guest = try player("Guest", transport: RuntimeNoticeTransport())
        defer {
            for store in [host, guest] {
                store.agentActivityTask?.cancel()
                store.tradeCenter?.close()
                store.linkBattleCenter?.close()
                store.setNearbyVisible(false)
            }
        }
        let card = try #require(host.game.tradeTrainer)
        if battle {
            let center = try #require(guest.linkBattleCenter)
            center.open()
            try #require(await wait { center.peers.contains(card) })
            center.request(card, rule: .single, size: .free)
        } else {
            let center = try #require(guest.tradeCenter)
            center.open()
            try #require(await wait { center.peers.contains(card) })
            center.request(card)
        }
        try #require(await wait { transport.notices.contains { $0.id.hasPrefix(GameNotificationRoute.nearbyRequestPrefix) } })
        let requests = transport.notices.filter { $0.id.hasPrefix(GameNotificationRoute.nearbyRequestPrefix) }
        #expect(requests.count == 1)
        let notice = try #require(requests.first)
        #expect(host.tradeCenter?.isOpen == false && host.linkBattleCenter?.isOpen == false)
        // Exercise both the live view's onChange and a click queued before the view appears.
        var opened: GameNotificationRoute?
        let forward = host.gameNotifications.onOpen
        host.gameNotifications.onOpen = { route in
            opened = route
            forward?(route)
        }
        if !alreadyMounted {
            host.gameNotifications.open(notice.id)
            try #require(await wait { host.notificationRoute != nil })
        }
        let view = NSHostingView(rootView: PetView(tokenUsageStore: host))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 144, height: 156),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.contentView = nil; window.close() }
        view.layoutSubtreeIfNeeded()
        if alreadyMounted {
            await Task.yield()
            host.gameNotifications.open(notice.id)
        }
        let route = try #require(opened)
        #expect(route.isNearbyRequest && route.kind == (battle ? .linkBattle : .trade))
        try #require(await wait {
            battle ? host.linkBattleCenter?.isOpen == true : host.tradeCenter?.isOpen == true
        })
        #expect(host.notificationRoute == nil)
        if battle {
            let center = try #require(host.linkBattleCenter)
            #expect(center.session?.id == route.targetId && center.session?.phase == .incoming)
            center.answer(false)
            #expect(try await wait { guest.linkBattleCenter?.session?.phase == .ended(.declined) })
        } else {
            let center = try #require(host.tradeCenter)
            #expect(center.session?.id == route.targetId && center.session?.phase == .incoming)
            center.decline()
            #expect(try await wait { guest.tradeCenter?.session?.phase == .ended(.declined) })
        }
        await host.notificationTask?.value
        #expect(transport.removed.contains(notice.id))
    }

    @Test func tokenLevelUpYieldsToMoveLearningAndRepeatedScansStayQuiet() async throws {
        let suite = "token-level-up-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 8)
        try LocalGameSaveStore(url: url).save(game)
        let transport = RuntimeNoticeTransport()
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: transport)
        await store.gameNotifications.observe(game: store.game, accountId: TokenUsageStore.localOwner)
        let levelTitle = L10n.t("펫이 토큰을 먹고 레벨업했어요!")
        let learningTitle = L10n.t("새로운 기술이 떠올랐어요!")
        for total in [1_000, 100_000, 244_000, 244_000] {
            await store.applyAgentActivity(.init(isActive: true, confirmedTokens: total))
            await store.notificationTask?.value
            if total == 1_000 { #expect(transport.notices.isEmpty) }
            if total == 100_000 {
                #expect(store.game.active?.progression.profile.level == 6)
                #expect(transport.notices.filter { $0.title == levelTitle }.count == 1)
            }
        }
        #expect(store.game.active?.progression.profile.level == 7)
        #expect(transport.notices.filter { $0.title == learningTitle }.count == 1)
        let levels = transport.notices.filter { $0.title == levelTitle }
        #expect(levels.count == 1 && levels.first?.body.contains("6") == true)
    }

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

    @Test func fullGaugeWaitsOnTheShownCooldownAndTheEncounterAppearsTheTickItReachesOneHundredPercent() async throws {
        let suite = "encounter-cooldown-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let resolved = Date()
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 8)
        _ = game.applyTokens(0, now: resolved)
        _ = game.applyTokens(40_000, now: resolved)
        #expect(game.pendingEncounter != nil)
        game.runAway(now: resolved)
        _ = game.applyTokens(80_000, now: resolved)
        #expect(game.pendingEncounter == nil && game.encounterProgress == 1)
        try LocalGameSaveStore(url: url).save(game)
        let idle = TokenUsageStore.DesktopSample(bundleID: nil, idleSeconds: 600, sessionActive: true, claudeComputerUseActive: false)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: RuntimeNoticeTransport(),
                                    reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"),
                                                                  codexRoot: folder.appendingPathComponent("codex")),
                                    readDesktopSample: { idle })

        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 0), now: resolved.addingTimeInterval(90))
        #expect(abs(store.encounterDisplayProgress - 0.5) < 0.0001 && store.game.pendingEncounter == nil)
        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 0), now: resolved.addingTimeInterval(179.9))
        #expect(store.encounterDisplayProgress < 1 && store.game.pendingEncounter == nil)
        await store.applyAgentActivity(.init(isActive: false, confirmedTokens: 0), now: resolved.addingTimeInterval(180))
        let encounter = try #require(store.game.pendingEncounter)
        #expect(store.encounterDisplayProgress == 1)
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game.pendingEncounter?.pokemon.id == encounter.pokemon.id)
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
        #expect(store.game.encounterXP == 10 && store.game.encounterProgressRemainder == 0)
        await sample(136, active: false); await sample(138, idle: 60); await sample(146)
        #expect(store.game.encounterXP == 10 && store.game.encounterProgressRemainder == 0)
        for second in stride(from: 150, through: 330, by: 2) {
            await store.observeDesktopEncounterActivity(bundleID: "dev.kdrag0n.MacVirt", idleSeconds: 90,
                sessionActive: true, claudeComputerUseActive: true, now: start.addingTimeInterval(Double(second)))
        }
        #expect(store.isAgentActive)
        #expect(store.game.encounterXP == 10 && store.game.pendingEncounter == nil)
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
extension LocalNotificationRuntimeTests {
    /// 2026-11-28 request: a battle that ends in a level-up with a new move shows the level-up first and then
    /// "wants to learn"; the notification comes with that line, not when the battle result is saved.
    @Test func battleLearningNotifiesWhenTheLearningLineAppears() async throws {
        let suite = "battle-learning-notice-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
        var player = try #require(game.active)
        player.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        var foe = GamePokemon(species: "Rattata", level: 100); foe.hp = 1
        foe.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150)]
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = 1; battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
        battle.playerConditions = ["ability-entered": 1]; battle.opponentConditions = ["ability-entered": 1]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let transport = RuntimeNoticeTransport()
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: transport,
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        await store.refreshNotificationPermission()
        await store.notificationTask?.value
        // As at launch (`TokenUsageStore.start`), the saved game is the baseline.
        await store.gameNotifications.observe(game: store.game, accountId: TokenUsageStore.localOwner)
        let title = L10n.t("새로운 기술이 떠올랐어요!")
        store.useMove(at: 0)
        await store.notificationTask?.value
        #expect(store.localBattleSteps.contains { $0.learningMove != nil })
        #expect(!transport.notices.contains { $0.title == title }) // Still on the battle and level-up lines.
        for _ in 0..<300 where store.localBattleSteps.first?.learningMove == nil && !store.localBattleSteps.isEmpty {
            store.advanceLocalBattleDialogue()
            await store.notificationTask?.value
            if store.localBattleSteps.first?.learningMove == nil { #expect(!transport.notices.contains { $0.title == title }) }
        }
        let prompt = try #require(store.localBattleSteps.first)
        let move = try #require(prompt.learningMove)
        await store.notificationTask?.value
        let notices = transport.notices.filter { $0.title == title }
        #expect(notices.count == 1)
        #expect(notices.first?.body == LearningText.invitation(pokemon: PokemonDisplayName.name(of: try #require(store.game.active)),
                                                              move: MoveDisplayName.name(for: move)))
    }
}

extension LocalNotificationRuntimeTests {
    /// 2026-11-28 audit: the evolution notice waited for nothing and came with the saved result, while the desktop pet's
    /// "오잉..?" bubble waits until that Pokémon's level-up lines are done. Both now wait for the dialogue.
    @Test func battleEvolutionNotifiesAfterTheLevelUpLines() async throws {
        let suite = "battle-evolution-notice-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
        var player = try #require(game.active)
        player.progression = PetProgression(profile: PetProfile(speciesName: "Bulbasaur", level: 15, experience: 1599))
        player.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        var foe = GamePokemon(species: "Rattata", level: 30); foe.hp = 1
        foe.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150)]
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = 1; battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
        battle.playerConditions = ["ability-entered": 1]; battle.opponentConditions = ["ability-entered": 1]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let transport = RuntimeNoticeTransport()
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: transport,
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        await store.refreshNotificationPermission()
        await store.notificationTask?.value
        await store.gameNotifications.observe(game: store.game, accountId: TokenUsageStore.localOwner)
        let title = L10n.t("어라? 몸이 반짝이고 있어요!")
        store.useMove(at: 0)
        await store.notificationTask?.value
        try #require(store.game.active?.progression.pendingEvolution != nil)
        for _ in 0..<300 where store.localBattleSteps.contains(where: { $0.experienceRecipient?.id == player.id }) {
            #expect(!transport.notices.contains { $0.title == title })
            if let step = store.localBattleSteps.first, let move = step.learningMove?.moveId {
                store.chooseBattleLearnedMove(pokemonID: player.id, moveID: move, replacing: -1)
            } else { store.advanceLocalBattleDialogue() }
            await store.notificationTask?.value
        }
        await store.notificationTask?.value
        #expect(transport.notices.filter { $0.title == title }.count == 1)
    }
}

private final class RuntimeNoticeTransport: GameNotificationTransport {
    var notices: [GameNotice] = []
    var removed: [String] = []
    func permission() async -> GameNotificationPermission { .allowed }
    func requestPermission() async throws -> Bool { true }
    func deliver(_ notice: GameNotice) async throws { notices.append(notice) }
    func remove(ids: [String]) { removed += ids }
}
