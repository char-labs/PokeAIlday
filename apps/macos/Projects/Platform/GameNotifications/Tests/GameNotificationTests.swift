import Foundation
import PetDomain
import Testing
import UserNotifications
@testable import GameNotifications

@MainActor
private final class NoticeTransport: GameNotificationTransport {
    var notices: [GameNotice] = []
    var removed: [String] = []
    var allowed: GameNotificationPermission = .allowed
    var shouldFail = false
    var liveIDs: Set<String> = []
    var beforeDelivery: (() async -> Void)?
    func permission() async -> GameNotificationPermission { allowed }
    func requestPermission() async throws -> Bool { allowed = .allowed; return true }
    func deliver(_ notice: GameNotice) async throws {
        if shouldFail { throw CocoaError(.fileWriteUnknown) }
        let hook = beforeDelivery; beforeDelivery = nil
        await hook?()
        notices.append(notice); liveIDs.insert(notice.id)
    }
    func remove(ids: [String]) { removed += ids; liveIDs.subtract(ids) }
}

private final class CountingNoticeDefaults: UserDefaults {
    var writes = 0

    override func set(_ value: Any?, forKey defaultName: String) {
        writes += 1
        super.set(value, forKey: defaultName)
    }
}

@MainActor
struct GameNotificationTests {
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "notices-\(UUID())")! }
    @Test(arguments: [GameNotificationRoute.Kind.trade, .linkBattle])
    func nearbyNotificationOpensTheRequestedSession(kind: GameNotificationRoute.Kind) async throws {
        let transport = NoticeTransport(), session = UUID(), owner = UUID()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: defaults())
        var opened: GameNotificationRoute?
        coordinator.onOpen = { opened = $0 }
        await coordinator.trade(session: session, title: "Request", body: "Gold", accountId: owner, kind: kind)
        let notice = try #require(transport.notices.first)
        coordinator.open(notice.id)
        #expect(opened?.kind == kind && opened?.targetId == session && opened?.accountId == owner)
    }

    @Test func resolvedRequestRetiresOnlyItsBannerAndKeepsLateClickIdentifiable() async throws {
        let transport = NoticeTransport(), session = UUID(), owner = UUID()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: defaults())
        await coordinator.trade(session: session, title: "Trade", body: "Request", accountId: owner, invitation: true)
        await coordinator.trade(session: session, title: "Trade", body: "Update", accountId: owner)
        let first = try #require(transport.notices.first)
        let last = try #require(transport.notices.last)
        coordinator.endInvitation(session, kind: .trade)
        #expect(transport.liveIDs == [last.id])
        var opened: GameNotificationRoute?
        coordinator.onOpen = { opened = $0 }
        coordinator.open(first.id)
        #expect(opened?.isNearbyRequest == true && opened?.targetId == session)
    }

    @Test func unchangedGameObservationsKeepTheStoredLedger() async throws {
        let suite = "notices-\(UUID())"
        let storage = try #require(CountingNoticeDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let coordinator = GameNotificationCoordinator(transport: NoticeTransport(), defaults: storage)
        let owner = UUID(), game = TrainerGame()
        await coordinator.observe(game: game, accountId: owner)
        let baseline = storage.writes
        #expect(baseline > 0)
        for _ in 0..<100 { await coordinator.observe(game: game, accountId: owner) }
        #expect(storage.writes == baseline)
    }

    @Test func weeklyRematchesUseBattleHoursAndPersistTheLeaderRoute() async throws {
        let transport = NoticeTransport(), storage = defaults(), owner = UUID()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: storage)
        coordinator.switchAccount(owner)
        await coordinator.refreshPermission()
        #expect(await coordinator.scheduleRematches(unlocked: false, accountId: owner))
        #expect(transport.notices.isEmpty)
        #expect(await coordinator.scheduleRematches(unlocked: true, accountId: owner))
        #expect(await coordinator.scheduleRematches(unlocked: true, accountId: owner))
        #expect(transport.notices.count == 8)
        let restored = GameNotificationCoordinator(transport: transport, defaults: storage)
        restored.switchAccount(owner)
        var opened: GameNotificationRoute?
        restored.onOpen = { opened = $0 }
        for notice in transport.notices {
            restored.open(notice.id)
            let badge = try #require(opened?.badge)
            let (weekday, slot) = GymRematch.schedule(for: badge)
            #expect(opened?.kind == .gymRematch && opened?.accountId == owner)
            let weekly = try #require(notice.weekly)
            let trigger = UNCalendarNotificationTrigger(dateMatching: weekly, repeats: true)
            let next = try #require(trigger.nextTriggerDate())
            #expect(GymRematch.isOpen(badge, at: next))
            #expect(Calendar.current.component(.hour, from: next) == slot.hours.lowerBound)
            #expect(weekly.weekday == weekday && weekly.hour == slot.hours.lowerBound)
            #expect(weekly.minute == 0 && weekly.second == 0 && weekly.timeZone == nil)
            #expect(notice.title.contains(badge.leaderName))
            #expect(notice.body.contains(slot == .afternoon ? "12:00~17:59" : "18:00~23:59"))
            #expect(notice.body.contains(GymRematch.invitation(for: badge)))
        }
        await restored.refreshPermission()
        let originalIDs = transport.liveIDs
        await L10n.$scopedLanguage.withValue(.english) {
            #expect(await restored.scheduleRematches(unlocked: true, accountId: owner))
        }
        #expect(transport.liveIDs == originalIDs && transport.notices.count == 16)
        #expect(transport.notices.last?.title.contains("Giovanni") == true)
        #expect(transport.notices.last?.body.contains("18:00–23:59") == true)
        #expect(await restored.scheduleRematches(unlocked: false, accountId: owner))
        #expect(transport.liveIDs.isEmpty)
        opened = nil
        restored.open(transport.notices[0].id)
        #expect(opened == nil)
    }

    @Test func johtoRematchesJoinAfterTheEighthJohtoBadgeAndOpenTheirLeader() async throws {
        let transport = NoticeTransport(), owner = UUID()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: defaults())
        coordinator.switchAccount(owner)
        await coordinator.refreshPermission()
        #expect(await coordinator.scheduleRematches(unlocked: true, accountId: owner))
        #expect(transport.liveIDs.count == 8)
        #expect(await coordinator.scheduleRematches(unlocked: true, johtoUnlocked: true, accountId: owner))
        #expect(transport.liveIDs.count == 16)
        var opened: [GameNotificationRoute] = []
        coordinator.onOpen = { opened.append($0) }
        for notice in transport.notices { coordinator.open(notice.id) }
        let johto = opened.compactMap(\.johtoBadge)
        #expect(Set(johto) == Set(JohtoGymBadge.allCases) && opened.filter { $0.badge == nil }.count == 8)
        let clair = try #require(transport.notices.first { $0.title.contains(JohtoGymBadge.rising.leaderName) })
        #expect(clair.body.contains(JohtoGym.invitation(for: .rising)))
        #expect(clair.weekly?.weekday == JohtoGym.schedule(for: .rising).weekday)
        // Kanto alone again (an older save restored): the Johto notices go, the Kanto ones stay.
        #expect(await coordinator.scheduleRematches(unlocked: true, accountId: owner))
        #expect(transport.liveIDs.count == 8)
    }

    @Test func rematchesFollowPermissionAndRetryUnregisteredRequests() async {
        let transport = NoticeTransport(), owner = UUID()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: defaults())
        coordinator.switchAccount(owner)
        transport.allowed = .denied
        await coordinator.refreshPermission()
        #expect(await coordinator.scheduleRematches(unlocked: true, accountId: owner))
        #expect(transport.notices.isEmpty)
        transport.allowed = .allowed; transport.shouldFail = true
        await coordinator.refreshPermission()
        #expect(await !coordinator.scheduleRematches(unlocked: true, accountId: owner))
        transport.shouldFail = false
        #expect(await coordinator.scheduleRematches(unlocked: true, accountId: owner))
        #expect(transport.liveIDs.count == 8)
        transport.allowed = .denied
        await coordinator.refreshPermission()
        #expect(await coordinator.scheduleRematches(unlocked: true, accountId: owner))
        #expect(transport.liveIDs.isEmpty)
    }

    /// A gauge trainer is announced as a challenge (spec 2026-12-04-local-trainer-battles).
    @Test func aTrainerEncounterIsAnnouncedAsAChallenge() async {
        let transport = NoticeTransport()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: defaults())
        await coordinator.encounter(id: UUID(), accountId: UUID(), trainerName: "반바지 꼬마")
        #expect(transport.notices.map(\.title) == ["트레이너와 눈이 마주쳤어요!"])
        #expect(transport.notices.first?.body == "반바지 꼬마가 승부를 걸어왔어요! 배틀에서 맞서 볼까요?")
    }

    @Test func wildIdentityIsOpaqueAndDuplicateSurvivesRestart() async {
        let transport = NoticeTransport(), storage = defaults(), account = UUID(), encounter = UUID()
        let first = GameNotificationCoordinator(transport: transport, defaults: storage)
        await first.encounter(id: encounter, accountId: account)
        await first.encounter(id: encounter, accountId: account)
        #expect(transport.notices.count == 1)
        let notice = transport.notices[0]
        #expect(UUID(uuidString: notice.id) != nil)
        #expect(notice.title == "풀숲에서 바스락…!" && !notice.body.contains("Pikachu"))
        let next = GameNotificationCoordinator(transport: transport, defaults: storage)
        next.switchAccount(account)
        var opened: GameNotificationRoute?
        next.onOpen = { opened = $0 }
        next.open(notice.id)
        #expect(opened?.targetId == encounter && opened?.kind == .encounter)
        await next.encounter(id: encounter, accountId: account)
        #expect(transport.notices.count == 1)
        next.switchAccount(UUID())
        opened = nil; next.open(notice.id)
        #expect(opened == nil && transport.removed.contains(notice.id))
    }
    @Test func invitationOnlyNotifiesRecipientPendingAndPermissionFailureDoesNotCrash() async {
        let transport = NoticeTransport(), account = UUID(), sender = UUID()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: defaults())
        let value = BattleInvitation(id: UUID(), senderId: sender, recipientId: account, senderName: "trainer", recipientName: "me",
                                     status: .pending, createdAt: Date(), expiresAt: Date().addingTimeInterval(300))
        transport.shouldFail = true
        await coordinator.invitations([value], accountId: account)
        #expect(coordinator.error != nil && transport.notices.isEmpty)
        // New event can proceed even if another delivery failed.
        transport.shouldFail = false
        await coordinator.encounter(id: UUID(), accountId: account)
        #expect(transport.notices.count == 1)
        await coordinator.invitations([value], accountId: sender)
        #expect(transport.notices.count == 1)
        await coordinator.invitations([value], accountId: account)
        #expect(transport.notices.last?.body.contains("trainer님이 배틀을 신청했어요.") == true)
        transport.allowed = .denied
        await coordinator.encounter(id: UUID(), accountId: account)
        #expect(coordinator.permission == .denied)
    }
    @Test func initialGrowthDoesNotBurstAndKoreanCopyUsesSharedText() async throws {
        let transport = NoticeTransport(), account = UUID()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: defaults())
        var game = TrainerGame(); game.chooseStarter("Bulbasaur")
        await coordinator.observe(game: game, accountId: account)
        await coordinator.observe(game: game, accountId: account)
        #expect(transport.notices.isEmpty)
        #expect(LearningText.invitation(pokemon: "피카츄", move: "전광석화") == "피카츄는 새로 전광석화를 배우고 싶다!")
        #expect(LearningText.nominative("이상해씨") == "이상해씨가")
        #expect(LearningText.nominative("리자몽") == "리자몽이")
    }
    /// Johto stage 6: a ready egg is announced once, and the tap opens the menu that hatches it.
    @Test func aReadyEggIsAnnouncedOnce() async throws {
        let transport = NoticeTransport(), account = UUID(), storage = defaults()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: storage)
        var game = TrainerGame(); game.chooseStarter("Bulbasaur")
        await coordinator.observe(game: game, accountId: account)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as! [String: Any]
        let egg = UUID()
        json["egg"] = ["id": egg.uuidString, "dexNumber": 175, "remainingTokens": 0, "receivedAt": 0]
        let ready = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        await coordinator.observe(game: ready, accountId: account)
        await coordinator.observe(game: ready, accountId: account)
        #expect(transport.notices.count == 1)
        #expect(transport.notices.first?.body.contains("알이 태어날") == true)
    }

    @Test func allPartyGrowthUsesConfirmedTransitionsAndExistingPendingDoesNotBurst() async throws {
        let transport = NoticeTransport(), account = UUID(), storage = defaults()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: storage)
        var game = TrainerGame(); game.chooseStarter("Bulbasaur")
        await coordinator.observe(game: game, accountId: account)
        let encoder = JSONEncoder()
        var json = try JSONSerialization.jsonObject(with: encoder.encode(game)) as! [String: Any]
        var members = json["pokemon"] as! [[String: Any]]
        var first = members[0]
        var progression = first["progression"] as! [String: Any]
        progression["pendingEvolution"] = ["sourceSpeciesName": "Bulbasaur", "targetSpeciesName": "Ivysaur", "level": 16]
        first["progression"] = progression
        var second = members[0]; second["id"] = UUID().uuidString
        let move = try JSONSerialization.jsonObject(with: encoder.encode(GameMove(name: "Tackle", power: 35, pp: 35, maxPP: 35)))
        second["learning"] = ["catalogVersion": "test", "level": 5, "species": 1, "processed": [], "pending": [move]]
        members = [first, second]; json["pokemon"] = members
        let pending = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        await coordinator.observe(game: pending, accountId: account)
        #expect(transport.notices.count == 2)
        #expect(transport.notices.contains { $0.body.contains("진화를 하고 싶어요") })
        #expect(transport.notices.contains { $0.body.contains("배우고 싶다!") })
        await coordinator.observe(game: pending, accountId: account)
        #expect(transport.notices.count == 2)
        let restarted = GameNotificationCoordinator(transport: transport, defaults: storage)
        await restarted.observe(game: pending, accountId: account)
        #expect(transport.notices.count == 2)
        let fresh = GameNotificationCoordinator(transport: transport, defaults: defaults())
        let freshAccount = UUID()
        await fresh.observe(game: pending, accountId: freshAccount)
        await fresh.observe(game: pending, accountId: freshAccount)
        #expect(transport.notices.count == 2)
    }

    @Test func serverFractionalTimestampsDecodeAndExpiredInvitesDoNotNotify() async throws {
        let account = UUID(), sender = UUID(), id = UUID()
        let json = """
        {"id":"\(id)","senderId":"\(sender)","recipientId":"\(account)","senderName":"trainer","recipientName":"me","status":"PENDING","createdAt":"2026-11-05T00:00:00.123456Z","expiresAt":"2026-11-05T00:05:00Z"}
        """
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let value = try decoder.decode(BattleInvitation.self, from: Data(json.utf8))
        #expect(value.id == id && value.createdAt < value.expiresAt)
        let transport = NoticeTransport()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: defaults())
        await coordinator.invitations([value], accountId: account)
        #expect(transport.notices.isEmpty)
    }

    @Test func resolvedEncounterIsRemovedAndItsOpaqueRouteCannotOpenAfterRestart() async {
        let transport = NoticeTransport(), storage = defaults(), account = UUID(), encounter = UUID()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: storage)
        await coordinator.encounter(id: encounter, accountId: account)
        let notice = transport.notices[0]
        await coordinator.observe(game: TrainerGame(), accountId: account)
        #expect(transport.removed.contains(notice.id))
        var opened = false
        coordinator.onOpen = { _ in opened = true }
        coordinator.open(notice.id)
        #expect(!opened)
        let restored = GameNotificationCoordinator(transport: transport, defaults: storage)
        restored.switchAccount(account); restored.onOpen = { _ in opened = true }
        restored.open(notice.id)
        #expect(!opened)
        await restored.encounter(id: encounter, accountId: account)
        #expect(transport.notices.count == 1)
    }

    @Test func startupKeepsCurrentEncounterButRemovesSupersededOnes() async throws {
        let transport = NoticeTransport(), storage = defaults(), account = UUID(), oldID = UUID()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: storage)
        var game = TrainerGame(); game.chooseStarter("Bulbasaur")
        game.establishTokenBaseline(0, resetsGrowth: false)
        _ = game.applyTokens(7_500)
        let current = try #require(game.pendingEncounter?.pokemon.id)
        await coordinator.encounter(id: oldID, accountId: account)
        let oldNotice = transport.notices[0]
        await coordinator.encounter(id: current, accountId: account)
        let currentNotice = transport.notices[1]
        let restored = GameNotificationCoordinator(transport: transport, defaults: storage)
        await restored.observe(game: game, accountId: account)
        #expect(transport.removed.contains(oldNotice.id))
        #expect(!transport.removed.contains(currentNotice.id))
        await restored.encounter(id: current, accountId: account)
        #expect(transport.notices.count == 2)
    }

    @Test func resolutionDuringDeliveryDoesNotLeaveALateStaleNotification() async {
        let transport = NoticeTransport(), account = UUID()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: defaults())
        transport.beforeDelivery = { await coordinator.observe(game: TrainerGame(), accountId: account) }
        await coordinator.encounter(id: UUID(), accountId: account)
        #expect(transport.notices.count == 1 && transport.liveIDs.isEmpty)
        var opened = false
        coordinator.onOpen = { _ in opened = true }
        coordinator.open(transport.notices[0].id)
        #expect(!opened)
    }

    @Test func failedOrUndecidedEncounterNoticeIsRetriedWhileTheEncounterWaits() async throws {
        let transport = NoticeTransport(), account = UUID()
        let coordinator = GameNotificationCoordinator(transport: transport, defaults: defaults())
        var game = TrainerGame(); game.chooseStarter("Bulbasaur")
        await coordinator.observe(game: game, accountId: account)
        game.establishTokenBaseline(0, resetsGrowth: false)
        _ = game.applyTokens(7_500)
        let waiting = game, id = try #require(game.pendingEncounter?.pokemon.id)
        transport.allowed = .notDetermined
        await coordinator.encounter(id: id, accountId: account)
        #expect(transport.notices.isEmpty)
        transport.allowed = .allowed
        await coordinator.observe(game: waiting, accountId: account)
        #expect(transport.notices.count == 1)
        await coordinator.observe(game: waiting, accountId: account)
        #expect(transport.notices.count == 1)
    }
}
