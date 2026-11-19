import AppUpdates
import Foundation
import GameNotifications
import PetDomain
import PetPresentation
import TokenUsageTracking

/// The account, server sync, server battle and PvP path. Dormant: the app runs offline and never creates one
/// (`TokenUsageStore.onlineSession` stays nil). Kept compiling so a future online release starts from it.
@MainActor
@Observable
final class OnlineGameSession: OnlineViewState {
    @ObservationIgnored unowned let store: TokenUsageStore
    @ObservationIgnored let syncClient: GameSyncClient
    var isSignedIn = false
    var hasSyncConflict = false
    var connectionPhase: GameConnectionPhase = .local
    var connectionRetryInFlight = false
    var deviceSessions: [DeviceSessionSummary] = []
    var accountOperationInFlight = false
    var battlePresentation: BattlePresentation?
    var battlePresentationGate = BattlePlaybackGate()
    var battleInvitations: [BattleInvitation] = []
    var pvpBattle: PvpBattle?
    var pvpBusy = false
    var pvpMessage: String?
    var pvpPollInFlight = false
    var dismissedPvpID: UUID?
    var invitationOwnerID: UUID?
    var invitationBusy = false
    var invitationMessage: String?
    var invitationPollInFlight = false
    var nextInvitationPoll = Date.distantPast
    var sendRequests: [UUID: UUID] = [:]
    var notificationOpenID = UUID()
    var encounterPolicy: (xp: Int, cooldown: TimeInterval)?
    var nextLearningRefresh = Date.distantPast
    var recoveryRequestID = UUID()
    var hasEstablishedTokenBaseline = false
    var refreshCount = 0
    var activityOutbox: ActivityOutbox?
    var activityQueueFailure = false
    var activitySyncInFlight = false
    var latestActivitySources: [ActivitySourceSnapshot] = []
    var sharedAuthoritativeGame: TrainerGame?
    var confirmedEncounterEpoch: String?
    var epochBoundaryPending = false
    @ObservationIgnored var refreshTask: Task<Void, Never>?

    var battleControlledElsewhere: Bool {
        store.game.activitySyncVersion == 1 && store.game.battle != nil &&
        store.game.battleControlDeviceId?.lowercased() != syncClient.currentDeviceIdentifier.uuidString.lowercased()
    }
    var requiresSaveReview: Bool { isSignedIn && syncClient.requiresSaveReview }
    /// Work an app update must wait for.
    var isBusy: Bool { activitySyncInFlight || accountOperationInFlight || invitationBusy }

    init(store: TokenUsageStore, syncClient: GameSyncClient = .shared) {
        self.store = store
        self.syncClient = syncClient
        let defaults = store.defaults
        let loadedGame = defaults.data(forKey: TokenUsageStore.gameKey).flatMap { try? JSONDecoder().decode(TrainerGame.self, from: $0) } ?? TrainerGame()
        store.game = loadedGame
        store.guidePokemonID = AdventureOnboardingPolicy.guideID(storedID: defaults.string(forKey: TokenUsageStore.guideKey), ownedIDs: loadedGame.pokemon.map(\.id))
        sharedAuthoritativeGame = loadedGame.activitySyncVersion == 1 ? loadedGame : nil
        isSignedIn = syncClient.isSignedIn
        hasSyncConflict = syncClient.hasPendingConflict
        store.syncStatus = syncClient.syncMessage
        connectionPhase = hasSyncConflict ? .conflict : syncClient.connectionPhase
        do {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("PokeAIlday", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            activityOutbox = try ActivityOutbox(fileURL: directory.appendingPathComponent("activity-outbox.json"))
        } catch {
            activityQueueFailure = true
            store.syncStatus = L10n.t("활동 전송 큐를 열지 못했습니다. 저장 공간과 접근 권한을 확인해 주세요")
        }
    }

    deinit { refreshTask?.cancel() }

    func start() {
        let initialAccount = syncClient.accountIdentifier
        store.gameNotifications.switchAccount(initialAccount)
        Task { [weak self] in
            guard let self else { return }
            await self.store.refreshNotificationPermission(request: true)
            if let initialAccount, initialAccount == self.syncClient.accountIdentifier {
                await self.store.gameNotifications.observe(game: self.sharedAuthoritativeGame ?? self.store.game, accountId: initialAccount)
            }
        }
        refresh()
        Task { await refreshGamePolicy() }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                self?.refresh()
                self?.refreshCount += 1
                await self?.refreshSharedActivity()
                await self?.refreshBattleInvitations()
                if self?.pvpBattle?.isActive == true { await self?.refreshPvpBattle() }
                if self?.refreshCount.isMultiple(of: 15) == true {
                    await self?.retryGameSaveSync()
                }
            }
        }
    }

    func stop() { refreshTask?.cancel(); refreshTask = nil }

    func refresh() {
        guard !store.preparingAppUpdate, !store.tokenScan.isRunning else { return }
        let reader = store.reader
        // A scan spanning an unconfirmed/new epoch can award growth, never a new encounter.
        let observedEpochId = epochBoundaryPending ? nil : confirmedEncounterEpoch
        epochBoundaryPending = false
        store.tokenScan.request(read: { reader.readObservation() }) { [weak self] observation in
            self?.apply(observation: observation, observedEpochId: observedEpochId)
        }
    }

    private func apply(observation: TokenUsageObservation, observedEpochId: String?) {
        guard !store.preparingAppUpdate else { return }
        guard !store.localSaveBlocked, !store.appUpdateBlocked, store.localBattleSteps.isEmpty else { return }
        latestActivitySources = observation.activitySources
        if store.game.activitySyncVersion == 1 {
            if syncClient.isSignedIn, !accountOperationInFlight, !syncClient.hasPendingConflict, let accountId = syncClient.accountIdentifier {
                do {
                    guard let activityOutbox else { activityQueueFailure = true; refreshSyncPresentation(); return }
                    _ = try activityOutbox.observe(accountId: accountId, sources: observation.activitySources, epochId: observedEpochId)
                    activityQueueFailure = false
                    updateActivityPreview(accountId: accountId)
                } catch {
                    activityQueueFailure = true
                    store.syncStatus = L10n.t("활동을 저장하지 못했습니다. 저장 공간을 확인해 주세요")
                }
            }
            return
        }
        guard !store.gameCommandInFlight, !accountOperationInFlight else { return }
        if !hasEstablishedTokenBaseline {
            hasEstablishedTokenBaseline = true
            let resetsGrowth = !UserDefaults.standard.bool(forKey: "tokenGrowthPolicyV2")
            store.game.establishTokenBaseline(observation.snapshot.totalTokens, resetsGrowth: resetsGrowth)
            save()
            UserDefaults.standard.set(true, forKey: "tokenGrowthPolicyV2")
        }

        let previousGame = store.game
        _ = store.game.applyTokens(observation.snapshot.totalTokens, createsLocalEncounter: false)
        if store.game.serverAuthority, isSignedIn, !hasSyncConflict, store.game.battle == nil,
           store.game.pokemon.contains(where: { $0.needsLearningRefresh || $0.ability == nil }), Date() >= nextLearningRefresh {
            nextLearningRefresh = Date().addingTimeInterval(30)
            persistLocally()
            performGameCommand("refreshLearning")
            return
        }
        if store.game != previousGame { save() }
        if let policy = encounterPolicy, isSignedIn, store.game.encounterXP >= policy.xp, store.game.pendingEncounter == nil, store.game.battle == nil,
           store.game.pendingCapturedPokemon == nil,
           store.game.lastResolvedAt.map({ Date().timeIntervalSince($0) >= policy.cooldown }) ?? true {
            performGameCommand("encounter")
        }
        if !store.game.serverAuthority { observeGrowthNotifications(store.game) }
    }

    func save() {
        guard let data = persistLocally(), !store.game.pokemon.isEmpty else { return }
        Task {
            guard !store.appUpdateBlocked, !store.preparingAppUpdate, store.game.activitySyncVersion != 1, syncClient.isSignedIn, !accountOperationInFlight, !store.gameCommandInFlight, !syncClient.hasPendingGameCommand else { return }
            await syncClient.sync(state: data)
            refreshSyncPresentation()
        }
    }

    @discardableResult
    func persistLocally() -> Data? {
        guard let data = try? JSONEncoder().encode(sharedAuthoritativeGame ?? store.game) else { return nil }
        store.defaults.set(data, forKey: TokenUsageStore.gameKey)
        return data
    }

    func openGameNotification(_ route: GameNotificationRoute) async {
        guard !store.preparingAppUpdate, syncClient.isSignedIn, syncClient.accountIdentifier == route.accountId else { return }
        let openID = UUID(); notificationOpenID = openID
        store.notificationMessage = L10n.t("최신 모험 소식을 확인하고 있어요.")
        // Never let a delayed request from another account overwrite this account's save.
        do {
            if route.kind == .invitation {
                let inbox = try await syncClient.fetchBattleInvitations()
                guard notificationOpenID == openID, syncClient.accountIdentifier == route.accountId, inbox.userId == route.accountId else { return }
                battleInvitations = inbox.invitations; invitationOwnerID = inbox.userId
            } else {
                guard !store.gameCommandInFlight, !accountOperationInFlight, !syncClient.hasPendingGameCommand else {
                    store.notificationMessage = L10n.t("진행 중인 작업이 끝난 뒤 알림을 다시 열어 주세요."); return
                }
                if let state = try await syncClient.pollGameSave() {
                    guard notificationOpenID == openID, !store.preparingAppUpdate, syncClient.accountIdentifier == route.accountId, !store.gameCommandInFlight, !accountOperationInFlight else { return }
                    try adoptSharedState(state)
                }
            }
            guard notificationOpenID == openID, !store.preparingAppUpdate, syncClient.accountIdentifier == route.accountId else { return }
            store.notificationRoute = GameNotificationRoute(id: UUID().uuidString, kind: route.kind, accountId: route.accountId, targetId: route.targetId)
            store.notificationMessage = nil
        } catch {
            guard notificationOpenID == openID, syncClient.accountIdentifier == route.accountId else { return }
            store.notificationMessage = L10n.t("최신 상태를 확인하지 못했습니다. 연결 후 다시 열어 주세요.")
        }
    }

    func showEncounterNotification(id: UUID) {
        guard let owner = syncClient.accountIdentifier, syncClient.isSignedIn else { return }
        let previous = store.notificationTask
        store.notificationTask = Task { [weak self] in
            await previous?.value
            guard let self, self.syncClient.isSignedIn, self.syncClient.accountIdentifier == owner else { return }
            await self.store.gameNotifications.encounter(id: id, accountId: owner)
        }
    }

    func observeGrowthNotifications(_ state: TrainerGame) {
        guard let owner = syncClient.accountIdentifier, syncClient.isSignedIn else { return }
        // Preserve state order across suspension without blocking game synchronization.
        let previous = store.notificationTask
        store.notificationTask = Task { [weak self] in
            await previous?.value
            guard let self, self.syncClient.accountIdentifier == owner, self.syncClient.isSignedIn else { return }
            await self.store.gameNotifications.observe(game: state, accountId: owner)
        }
    }

    func checkpointForAppUpdate() throws {
        guard !activityQueueFailure, let activityOutbox else { throw AppUpdateFailure.localSaveFailed }
        try activityOutbox.checkpoint()
        let data = try JSONEncoder().encode(sharedAuthoritativeGame ?? store.game)
        store.defaults.set(data, forKey: TokenUsageStore.gameKey)
        guard store.defaults.synchronize() else { throw AppUpdateFailure.localSaveFailed }
    }
}
