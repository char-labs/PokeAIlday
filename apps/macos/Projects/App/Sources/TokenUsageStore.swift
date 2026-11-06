import AppUpdates
import Foundation
import AppKit
import PetDomain
import PetPresentation
import TokenUsageTracking
import GameNotifications

@MainActor
final class TokenUsageStore: TokenUsageViewState {
    @Published private(set) var game: TrainerGame
    @Published private(set) var isSignedIn: Bool
    @Published private(set) var hasSyncConflict: Bool
    @Published private(set) var syncStatus: String?
    @Published private(set) var connectionPhase: GameConnectionPhase = .local
    @Published private(set) var connectionIssue: String?
    @Published private var guidePokemonID: UUID?
    private static let guideKey = "first-pokemon-guide-id"
    private var connectionRetryInFlight = false
    var firstPokemonGuide: String? { game.pokemon.first { $0.id == guidePokemonID }?.name }
    var canChooseStarter: Bool {
        AdventureOnboardingPolicy.canStart(hasPokemon: !game.pokemon.isEmpty,
            busy: accountOperationInFlight || gameCommandInFlight || appUpdateBlocked || preparingAppUpdate,
            conflict: hasSyncConflict, requiresReview: isSignedIn && syncClient.requiresSaveReview)
    }
    func dismissFirstPokemonGuide() {
        guidePokemonID = nil
        defaults.removeObject(forKey: Self.guideKey)
    }
    func dismissConnectionIssue() { connectionIssue = nil }
    @Published private(set) var deviceSessions: [DeviceSessionSummary] = []
    @Published private(set) var rosterMaximumPokemonCount = TrainerGame.maximumPokemonCount
    @Published private(set) var isAgentActive = false
    @Published private(set) var accountOperationInFlight = false
    @Published private(set) var accountMessage: String?
    var battleControlledElsewhere: Bool {
        game.activitySyncVersion == 1 && game.battle != nil &&
        game.battleControlDeviceId?.lowercased() != syncClient.currentDeviceIdentifier.uuidString.lowercased()
    }
    func takeBattleControl() { performGameCommand("takeControl") }

    func endAccountSession(deletingAccount: Bool) async {
        guard !accountOperationInFlight, !gameCommandInFlight else { return }
        accountOperationInFlight = true
        defer { accountOperationInFlight = false }
        do {
            desktopActivity.reset()
            try activityOutbox?.suspendCollection()
            try await syncClient.endAccountSession(deletingAccount: deletingAccount)
            if deletingAccount {
                game = TrainerGame()
                sharedAuthoritativeGame = nil
                defaults.removeObject(forKey: Self.gameKey)
                defaults.removeObject(forKey: "tokenGrowthPolicyV2")
                hasEstablishedTokenBaseline = false
                battlePresentation = nil
            }
            deviceSessions = []
            accountMessage = deletingAccount ? "회원탈퇴가 완료되었습니다." : "로그아웃했습니다. 펫은 이 Mac에 남아 있습니다."
            refreshSyncPresentation()
        } catch {
            accountMessage = "처리하지 못했습니다. 서버 연결을 확인하고 다시 시도해 주세요."
            refreshSyncPresentation()
        }
    }
    @Published private(set) var serverStoreOffers: [StoreOffer] = []
    @Published private(set) var gameCommandInFlight = false
    @Published private(set) var recoveryOptions: RecoveryItemOptions?
    @Published private(set) var isLoadingRecoveryOptions = false
    @Published private(set) var recoveryMessage: String?
    func acknowledgeGymEntrance(_ id: UUID) {
        if gymEntranceOpponentID == id { gymEntranceOpponentID = nil }
    }
    @Published private(set) var gymEntranceOpponentID: UUID?
    @Published private(set) var battlePresentation: BattlePresentation?
    @Published private(set) var battleFeedback: String?
    private var battlePresentationGate = BattlePlaybackGate()
    private var nextLearningRefresh = Date.distantPast
    func refreshLearnedMoves() { performGameCommand("refreshLearning") }
    func chooseLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if !game.serverAuthority {
            game.chooseLocalMove(pokemonID: pokemonID, moveID: moveID, slot: slot)
            save()
            return
        }
        performGameCommand("learnMove", item: String(moveID), pokemonID: pokemonID, moveSlot: slot)
    }
    func acknowledgeBattlePresentation(_ id: UUID) {
        if battlePresentation?.id == id { battlePresentation = nil }
    }
    private var recoveryRequestID = UUID()
    private var encounterPolicy: (xp: Int, cooldown: TimeInterval)?
    private let reader = LocalTokenUsageReader()
    private let tokenScan = TokenUsageScan()
    private let defaults: UserDefaults
    private let syncClient = GameSyncClient.shared
    private var preparingAppUpdate = false
    private var appUpdateBlocked = false
    func setAppUpdateBlocked(_ blocked: Bool) { appUpdateBlocked = blocked }
    private let notificationTransport = SystemGameNotificationTransport()
    private lazy var gameNotifications = GameNotificationCoordinator(transport: notificationTransport, defaults: defaults)
    @Published private(set) var notificationStatus = "알림 권한 확인 중"
    @Published private(set) var notificationRoute: GameNotificationRoute?
    @Published private(set) var notificationMessage: String?
    @Published private(set) var battleInvitations: [BattleInvitation] = []
    @Published private(set) var pvpBattle: PvpBattle?
    @Published private(set) var pvpBusy = false
    @Published private(set) var pvpMessage: String?
    private var pvpPollInFlight = false
    private var dismissedPvpID: UUID?
    @Published private(set) var invitationOwnerID: UUID?
    @Published private(set) var invitationBusy = false
    @Published private(set) var invitationMessage: String?
    private var invitationPollInFlight = false
    private var nextInvitationPoll = Date.distantPast
    private var sendRequests: [UUID: UUID] = [:]
    private var notificationOpenID = UUID()
    private var notificationTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var activityWindow = AgentActivityWindow()
    private let desktopActivity = DesktopActivityMonitor()
    private var hasEstablishedTokenBaseline = false
    private var refreshCount = 0
    private var activityOutbox: ActivityOutbox?
    private var activityQueueFailure = false
    private var activitySyncInFlight = false
    private var latestActivitySources: [ActivitySourceSnapshot] = []
    private var sharedAuthoritativeGame: TrainerGame?
    private var confirmedEncounterEpoch: String?
    private var epochBoundaryPending = false
    private static let gameKey = "trainer-game"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let loadedGame = defaults.data(forKey: Self.gameKey).flatMap { try? JSONDecoder().decode(TrainerGame.self, from: $0) } ?? TrainerGame()
        game = loadedGame
        guidePokemonID = AdventureOnboardingPolicy.guideID(storedID: defaults.string(forKey: Self.guideKey), ownedIDs: loadedGame.pokemon.map(\.id))
        sharedAuthoritativeGame = loadedGame.activitySyncVersion == 1 ? loadedGame : nil
        isSignedIn = syncClient.isSignedIn
        hasSyncConflict = syncClient.hasPendingConflict
        syncStatus = syncClient.syncMessage
        connectionPhase = hasSyncConflict ? .conflict : syncClient.connectionPhase
        do {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("PokeAIlday", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            activityOutbox = try ActivityOutbox(fileURL: directory.appendingPathComponent("activity-outbox.json"))
        } catch {
            activityQueueFailure = true
            syncStatus = "활동 전송 큐를 열지 못했습니다. 저장 공간과 접근 권한을 확인해 주세요"
        }
    }

    deinit { refreshTask?.cancel(); notificationTask?.cancel() }

    func start() {
        guard refreshTask == nil else { return }
        notificationTransport.onOpen = { [weak self] id in self?.gameNotifications.open(id) }
        gameNotifications.onOpen = { [weak self] route in Task { await self?.openGameNotification(route) } }
        let initialAccount = syncClient.accountIdentifier
        gameNotifications.switchAccount(initialAccount)
        Task { [weak self] in
            guard let self else { return }
            await self.refreshNotificationPermission(request: true)
            if let initialAccount, initialAccount == self.syncClient.accountIdentifier {
                await self.gameNotifications.observe(game: self.sharedAuthoritativeGame ?? self.game, accountId: initialAccount)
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

    func chooseStarter(_ species: String) {
        guard canChooseStarter else { return }
        game.chooseStarter(species)
        if let pokemon = game.active {
            guidePokemonID = pokemon.id
            defaults.set(pokemon.id.uuidString, forKey: Self.guideKey)
        }
        save(); refresh()
    }
    func chooseActive(_ id: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if game.activitySyncVersion == 1 { performGameCommand("chooseActive", pokemonID: id); return }
        game.chooseActive(id); save()
    }
    func startBattle() { performGameCommand("startBattle") }
    func startGym(_ badge: GymBadge) { performGameCommand("startGym", item: badge.rawValue) }
    func switchGym(to id: UUID) { performGameCommand("switchGym", pokemonID: id) }
    func forfeitGym() { performGameCommand("forfeitGym") }
    func runAway() {
        performGameCommand("runAway")

        save()
    }
    func useMove(at slot: Int) { performGameCommand("strike", item: String(slot)) }
    func resolveVictory(capture: Bool) {
        guard game.activitySyncVersion != 1 else { return }
        game.resolveVictory(capture: capture); save()
    }
    func purchase(_ item: InventoryItem) { performGameCommand("purchase", item: item.rawValue) }
    func useItem(_ item: InventoryItem, moveSlot: Int?) { performGameCommand("useItem", item: item.rawValue, moveSlot: moveSlot) }
    func useItem(_ item: InventoryItem, on pokemonID: UUID, moveSlot: Int?) {
        performGameCommand("useItem", item: item.rawValue, pokemonID: pokemonID, moveSlot: moveSlot)
    }

    func loadRecoveryOptions(for item: InventoryItem) async {
        let id = UUID()
        recoveryRequestID = id
        recoveryOptions = nil
        recoveryMessage = nil
        isLoadingRecoveryOptions = true
        defer { if recoveryRequestID == id { isLoadingRecoveryOptions = false } }
        do {
            let result = try await syncClient.recoveryOptions(item: item.rawValue, state: JSONEncoder().encode(game))
            guard recoveryRequestID == id, !Task.isCancelled else { return }
            recoveryOptions = result
        } catch {
            guard recoveryRequestID == id, !Task.isCancelled else { return }
            recoveryMessage = "사용 가능 여부를 확인하지 못했습니다. 로그인과 연결을 확인한 뒤 다시 시도해 주세요."
        }
    }
    func throwBall(_ ball: InventoryItem) { performGameCommand("capture", item: ball.rawValue) }
    func usePotion() { useItem(.potion, moveSlot: nil) }
    func useEther() { useItem(.ether, moveSlot: nil) }
    func freeRest() { performGameCommand("rest") }
    func acceptPendingEvolution() {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if game.activitySyncVersion == 1 { performGameCommand("acceptEvolution"); return }
        game.acceptEvolution()
        save()
        if game.serverAuthority { performGameCommand("refreshLearning") }
    }
    func cancelPendingEvolution() {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if game.activitySyncVersion == 1 { performGameCommand("cancelEvolution"); return }
        game.cancelEvolution(); save()
    }

    func resolveSyncConflict(useServer: Bool) {
        guard !accountOperationInFlight, !gameCommandInFlight, !appUpdateBlocked,
              useServer || !game.pokemon.isEmpty else { return }
        if let data = syncClient.resolveConflict(useServer: useServer),
           let remoteGame = try? JSONDecoder().decode(TrainerGame.self, from: data) {
            game = remoteGame
            sharedAuthoritativeGame = remoteGame.activitySyncVersion == 1 ? remoteGame : nil
            persistLocally()
            if let canonical = try? JSONEncoder().encode(remoteGame) {
                syncClient.markSynced(state: canonical)
            }
        }
        if !useServer { save() }
        refreshSyncPresentation()
        Task { await refreshSharedActivity() }
    }

    func resolveRosterRelease(releasing id: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if game.serverAuthority { performGameCommand("release", pokemonID: id); return }
        game.resolveRosterRelease(releasing: id, maximumPokemonCount: rosterMaximumPokemonCount)
        save()
    }

    func signInAndSync() async {
        guard !accountOperationInFlight, !gameCommandInFlight, !appUpdateBlocked, !preparingAppUpdate else { return }
        accountOperationInFlight = true
        connectionPhase = .checking
        connectionIssue = nil
        defer { accountOperationInFlight = false; refreshSyncPresentation() }
        do {
            await refreshGamePolicy()
            let localData = try JSONEncoder().encode(game)
            if let serverData = try await syncClient.signIn(localState: localData) {
                if let serverGame = try? JSONDecoder().decode(TrainerGame.self, from: serverData) {
                    game = serverGame
                    sharedAuthoritativeGame = serverGame.activitySyncVersion == 1 ? serverGame : nil
                    persistLocally()
                }
            } else if !syncClient.hasPendingConflict, !game.pokemon.isEmpty {
                let local = try JSONEncoder().encode(game)
                await syncClient.sync(state: local)
            }
            refreshSyncPresentation()
            await refreshSharedActivity()
        } catch {
            syncClient.reportSignInFailure()
            refreshSyncPresentation()
            connectionIssue = syncStatus
        }
    }

    func restoreAdventure() async {
        guard !accountOperationInFlight, !gameCommandInFlight, !appUpdateBlocked, !preparingAppUpdate else { return }
        accountOperationInFlight = true
        connectionPhase = .checking
        connectionIssue = nil
        defer { accountOperationInFlight = false; refreshSyncPresentation() }
        do {
            if syncClient.isSignedIn { _ = try await syncClient.inspectExistingSave() }
            else { _ = try await syncClient.signIn(localState: JSONEncoder().encode(game)) }
        } catch {
            syncClient.reportSignInFailure()
            connectionIssue = syncClient.syncMessage
        }
    }

    func retryConnection() async {
        guard !connectionRetryInFlight, !accountOperationInFlight, !gameCommandInFlight, !appUpdateBlocked, !preparingAppUpdate else { return }
        connectionRetryInFlight = true
        defer { connectionRetryInFlight = false }
        connectionIssue = nil
        if !isSignedIn { await signInAndSync(); return }
        if syncClient.requiresSaveReview || game.pokemon.isEmpty { await restoreAdventure(); return }
        guard !hasSyncConflict else { return }
        connectionPhase = .checking
        await retryGameSaveSync()
        refreshSyncPresentation()
    }

    private func refreshGamePolicy() async {
        if let catalog = try? await syncClient.fetchWildCatalog() {
            encounterPolicy = (catalog.rules.encounterXP, TimeInterval(catalog.rules.encounterCooldownSeconds ?? catalog.rules.cooldownSeconds))
            serverStoreOffers = (catalog.rules.balls + catalog.rules.items).compactMap { offer in
                guard let item = InventoryItem(rawValue: offer.id) else { return nil }
                return StoreOffer(item: item, price: offer.price, requiredBadgeTier: offer.requiredBadges, requiredPetLevel: offer.requiredLevel)
            }
        }
        guard let policy = try? await syncClient.fetchGamePolicy(),
              (1...TrainerGame.maximumPokemonCount).contains(policy.roster.maximumPokemonCount) else { return }
        rosterMaximumPokemonCount = policy.roster.maximumPokemonCount
    }

    func refreshDeviceSessions() async {
        do {
            deviceSessions = try await syncClient.fetchDeviceSessions().map {
                DeviceSessionSummary(id: $0.deviceId, deviceName: $0.deviceName, lastSeenAt: $0.lastSeenAt)
            }
        } catch {
            syncClient.reportDeviceSessionFailure()
        }
        refreshSyncPresentation()
    }

    func revokeDeviceSession(_ id: UUID) async {
        do {
            if id == syncClient.currentDeviceIdentifier { try activityOutbox?.suspendCollection() }
            try await syncClient.revokeDeviceSession(id)
            deviceSessions.removeAll { $0.id == id }
        } catch {
            syncClient.reportDeviceSessionFailure()
        }
        refreshSyncPresentation()
    }

    private func refresh() {
        guard !preparingAppUpdate, !tokenScan.isRunning else { return }
        let reader = reader
        // A scan spanning an unconfirmed/new epoch can award growth, never a new encounter.
        let observedEpochId = epochBoundaryPending ? nil : confirmedEncounterEpoch
        epochBoundaryPending = false
        tokenScan.request(read: { reader.readObservation() }) { [weak self] observation in
            self?.apply(observation: observation, observedEpochId: observedEpochId)
        }
    }

    private func apply(observation: TokenUsageObservation, observedEpochId: String?) {
        guard !preparingAppUpdate else { return }
        desktopActivity.observe(cliObserved: observation.newlyObservedTokens > 0,
            enabled: !appUpdateBlocked && game.battle == nil && pvpBattle?.isActive != true)
        latestActivitySources = observation.activitySources
        if game.activitySyncVersion == 1 {
            activityWindow.record(newlyObservedTokens: observation.newlyObservedTokens)
            isAgentActive = activityWindow.isActive() || desktopActivity.isActive
            if syncClient.isSignedIn, !accountOperationInFlight, !syncClient.hasPendingConflict, let accountId = syncClient.accountIdentifier {
                do {
                    guard let activityOutbox else { activityQueueFailure = true; refreshSyncPresentation(); return }
                    _ = try activityOutbox.observe(accountId: accountId, sources: observation.activitySources, epochId: observedEpochId)
                    activityQueueFailure = false
                    updateActivityPreview(accountId: accountId)
                } catch {
                    activityQueueFailure = true
                    syncStatus = "활동을 저장하지 못했습니다. 저장 공간을 확인해 주세요"
                }
            }
            return
        }
        guard !gameCommandInFlight, !accountOperationInFlight else { return }
        if hasEstablishedTokenBaseline {
            activityWindow.record(newlyObservedTokens: observation.newlyObservedTokens)
        } else {
            hasEstablishedTokenBaseline = true
            let resetsGrowth = !UserDefaults.standard.bool(forKey: "tokenGrowthPolicyV2")
            game.establishTokenBaseline(observation.snapshot.totalTokens, resetsGrowth: resetsGrowth)
            save()
            UserDefaults.standard.set(true, forKey: "tokenGrowthPolicyV2")
        }
        isAgentActive = activityWindow.isActive() || desktopActivity.isActive

        let previousGame = game
        _ = game.applyTokens(observation.snapshot.totalTokens, createsLocalEncounter: false)
        if game.serverAuthority, isSignedIn, !hasSyncConflict, game.battle == nil,
           game.pokemon.contains(where: { $0.needsLearningRefresh || $0.ability == nil }), Date() >= nextLearningRefresh {
            nextLearningRefresh = Date().addingTimeInterval(30)
            persistLocally()
            performGameCommand("refreshLearning")
            return
        }
        if game != previousGame { save() }
        if let policy = encounterPolicy, isSignedIn, game.encounterXP >= policy.xp, game.pendingEncounter == nil, game.battle == nil,
           game.pendingCapturedPokemon == nil,
           game.lastResolvedAt.map({ Date().timeIntervalSince($0) >= policy.cooldown }) ?? true {
            performGameCommand("encounter")
        }
        if !game.serverAuthority { observeGrowthNotifications(game) }
    }

    func prepareForAppUpdate() async throws {
        preparingAppUpdate = true
        refreshTask?.cancel(); refreshTask = nil
        tokenScan.cancel()
        let deadline = Date().addingTimeInterval(10)
        while gameCommandInFlight || activitySyncInFlight || accountOperationInFlight || invitationBusy {
            guard Date() < deadline else { throw AppUpdateFailure.localSaveFailed }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard !activityQueueFailure, let activityOutbox else { throw AppUpdateFailure.localSaveFailed }
        try activityOutbox.checkpoint()
        let data = try JSONEncoder().encode(sharedAuthoritativeGame ?? game)
        defaults.set(data, forKey: Self.gameKey)
        guard defaults.synchronize() else { throw AppUpdateFailure.localSaveFailed }
    }

    func resumeAfterFailedAppUpdate() {
        preparingAppUpdate = false
        start()
    }

    private func save() {
        guard let data = persistLocally(), !game.pokemon.isEmpty else { return }
        Task {
            guard !appUpdateBlocked, !preparingAppUpdate, game.activitySyncVersion != 1, syncClient.isSignedIn, !accountOperationInFlight, !gameCommandInFlight, !syncClient.hasPendingGameCommand else { return }
            await syncClient.sync(state: data)
            refreshSyncPresentation()
        }
    }

    private func retryGameSaveSync() async {
        guard !appUpdateBlocked, !preparingAppUpdate, !game.pokemon.isEmpty, !syncClient.requiresSaveReview else { return }
        if game.activitySyncVersion == 1 { await refreshSharedActivity(); return }
        guard !accountOperationInFlight, !gameCommandInFlight, !syncClient.hasPendingGameCommand, syncClient.isSignedIn, !syncClient.hasPendingConflict,
              let data = try? JSONEncoder().encode(game) else { return }
        await syncClient.sync(state: data)
        refreshSyncPresentation()
    }

    private func refreshSyncPresentation() {
        isSignedIn = syncClient.isSignedIn
        gameNotifications.switchAccount(isSignedIn ? syncClient.accountIdentifier : nil)
        if !isSignedIn || invitationOwnerID != syncClient.accountIdentifier {
            battleInvitations = []; invitationOwnerID = nil; notificationRoute = nil; sendRequests = [:]
            pvpBattle = nil; pvpMessage = nil; dismissedPvpID = nil
        }
        hasSyncConflict = syncClient.hasPendingConflict
        connectionPhase = activityQueueFailure ? .pending : hasSyncConflict ? .conflict :
            (syncClient.requiresSaveReview ? .needsReview : (!isSignedIn ? .local : syncClient.connectionPhase))
        if AdventureOnboardingPolicy.guideID(storedID: guidePokemonID?.uuidString, ownedIDs: game.pokemon.map(\.id)) == nil {
            dismissFirstPokemonGuide()
        }
        syncStatus = activityQueueFailure ? "활동 전송 큐를 저장하지 못했습니다. 저장 공간과 접근 권한을 확인해 주세요" : syncClient.syncMessage
    }

    @discardableResult
    private func persistLocally() -> Data? {
        guard let data = try? JSONEncoder().encode(sharedAuthoritativeGame ?? game) else { return nil }
        defaults.set(data, forKey: Self.gameKey)
        return data
    }

    private func performGameCommand(_ action: String, item: String? = nil, pokemonID: UUID? = nil, moveSlot: Int? = nil) {
        guard pvpBattle?.isActive != true else { pvpMessage = "통신대전이 끝난 뒤 변경할 수 있습니다."; return }
        guard !preparingAppUpdate, !appUpdateBlocked, !accountOperationInFlight, !gameCommandInFlight else { return }
        if battleControlledElsewhere, ["strike", "capture", "useItem", "runAway", "switchGym", "forfeitGym"].contains(action) {
            battleFeedback = "다른 기기에서 배틀 중입니다. 이 Mac에서 이어하기를 선택해 주세요"
            return
        }
        connectionIssue = nil
        guard syncClient.isSignedIn else {
            syncStatus = "야생 조우와 상점 이용을 위해 GitHub 로그인이 필요합니다"
            connectionIssue = syncStatus
            return
        }
        guard !syncClient.requiresSaveReview, !hasSyncConflict else {
            connectionIssue = "기존 모험과 저장본을 먼저 확인해 주세요"
            return
        }
        gameCommandInFlight = true
        battleFeedback = nil
        Task {
            defer { gameCommandInFlight = false }
            do {
                try await syncClient.prepareGameCommand(state: JSONEncoder().encode(game))
                let data = try await syncClient.gameCommand(id: UUID(), action: action, item: item, pokemonID: pokemonID, moveSlot: moveSlot,
                    controlGeneration: game.activitySyncVersion == 1 ? game.battleControlGeneration : nil)
                try adoptSharedState(data)
                gymEntranceOpponentID = action == "startGym" && !syncClient.commandWasSuperseded ? game.battle?.wild.id : nil
                syncClient.markSynced(state: try JSONEncoder().encode(game))
                if let presentation = syncClient.latestBattlePresentation, battlePresentationGate.claim(presentation.id) {
                    battlePresentation = presentation
                }
                refreshSyncPresentation()
                if syncClient.commandWasSuperseded {
                    battleFeedback = "다른 기기의 최신 상태를 반영했습니다. 행동을 다시 선택해 주세요"
                } else if action == "claimEncounterNotification", let id = game.pendingEncounter?.pokemon.id {
                    showEncounterNotification(id: id)
                }
                if action == "useItem", let item, let inventoryItem = InventoryItem(rawValue: item) {
                    recoveryMessage = game.message
                    await loadRecoveryOptions(for: inventoryItem)
                    recoveryMessage = game.message
                }
            } catch {
                refreshSyncPresentation()
                syncStatus = game.activitySyncVersion == 1 ? "서버 요청 대기 중 · 연결을 확인한 뒤 다시 시도해 주세요" : "서버 요청을 완료하지 못했습니다. 연결과 저장본을 확인해 주세요"
                battleFeedback = GameSyncClient.commandFeedback(for: error)
                connectionIssue = battleFeedback
                if action == "useItem" {
                    recoveryMessage = "도구 사용을 확인하지 못했습니다. 상태가 바뀌었을 수 있으니 사용 가능 여부를 다시 확인해 주세요."
                }
            }
        }
    }

    private func refreshSharedActivity() async {
        guard !appUpdateBlocked, !preparingAppUpdate, !game.pokemon.isEmpty, !syncClient.requiresSaveReview else { return }
        guard pvpBattle?.isActive != true else { return }
        guard activityOutbox != nil else { activityQueueFailure = true; refreshSyncPresentation(); return }
        guard !activitySyncInFlight, !accountOperationInFlight, !gameCommandInFlight,
              syncClient.isSignedIn, !syncClient.hasPendingConflict else { return }
        activitySyncInFlight = true
        defer { activitySyncInFlight = false; refreshSyncPresentation() }
        do {
            if !syncClient.activitySyncEnabled || game.activitySyncVersion != 1 {
                let state = try await syncClient.activateActivitySync(state: JSONEncoder().encode(game))
                try adoptSharedState(state)
                if let accountId = syncClient.accountIdentifier, !latestActivitySources.isEmpty {
                    _ = try activityOutbox?.observe(accountId: accountId, sources: latestActivitySources, epochId: game.encounterEpochId)
                }
            }
            guard let accountId = syncClient.accountIdentifier else { return }
            for batch in activityOutbox?.pendingBatches(accountId: accountId) ?? [] {
                guard !gameCommandInFlight, !accountOperationInFlight else { return }
                let state = try await syncClient.uploadActivities(batch)
                try adoptSharedState(state)
                try activityOutbox?.acknowledge(accountId: accountId, batchId: batch.batchId)
                updateActivityPreview(accountId: accountId)
            }
            if !gameCommandInFlight, let heartbeat = desktopActivity.heartbeat() {
                let state = try await syncClient.uploadDesktopActivity(provider: heartbeat.provider, seconds: heartbeat.seconds, epochId: game.encounterEpochId)
                try adoptSharedState(state)
            }
            if let state = try await syncClient.pollGameSave(), !gameCommandInFlight {
                try adoptSharedState(state)
            }
            if gameNotifications.permission == .allowed, game.pendingEncounter != nil, !game.encounterNotificationClaimed, !gameCommandInFlight {
                performGameCommand("claimEncounterNotification")
            }
        } catch {
            desktopActivity.reset()
            syncClient.reportActivitySyncFailure()
        }
    }

    private func adoptSharedState(_ state: Data) throws {
        let previousEncounterID = game.pendingEncounter?.pokemon.id
        game = try JSONDecoder().decode(TrainerGame.self, from: state)
        if confirmedEncounterEpoch != game.encounterEpochId {
            desktopActivity.reset()
            confirmedEncounterEpoch = game.encounterEpochId
            epochBoundaryPending = true
        }
        sharedAuthoritativeGame = game.activitySyncVersion == 1 ? game : nil
        persistLocally()
        syncClient.markSynced(state: try JSONEncoder().encode(game))
        if battleControlledElsewhere { battlePresentation = nil }
        observeGrowthNotifications(game)
        if game.activitySyncVersion != 1, let id = game.pendingEncounter?.pokemon.id, previousEncounterID != id {
            showEncounterNotification(id: id)
        }
    }

    private func updateActivityPreview(accountId: UUID) {
        guard let canonical = sharedAuthoritativeGame else { return }
        let pending = activityOutbox?.pendingBatches(accountId: accountId) ?? []
        let credits = pending.flatMap(\.activities).reduce(Int64(0)) { total, range in
            let (sum, overflow) = total.addingReportingOverflow(range.endCredit - range.startCredit)
            return overflow ? Int64.max : sum
        }
        game = canonical.activityPreview(credits: credits)
    }

    private func showEncounterNotification(id: UUID) {
        guard let owner = syncClient.accountIdentifier, syncClient.isSignedIn else { return }
        Task { [weak self] in
            guard let self, self.syncClient.accountIdentifier == owner else { return }
            await self.gameNotifications.encounter(id: id, accountId: owner)
        }
    }
    private func observeGrowthNotifications(_ state: TrainerGame) {
        guard let owner = syncClient.accountIdentifier, syncClient.isSignedIn else { return }
        // Preserve state order across suspension without blocking game synchronization.
        let previous = notificationTask
        notificationTask = Task { [weak self] in
            await previous?.value
            guard let self, self.syncClient.accountIdentifier == owner, self.syncClient.isSignedIn else { return }
            await self.gameNotifications.observe(game: state, accountId: owner)
        }
    }
    func refreshNotificationPermission(request: Bool = false) async {
        await gameNotifications.refreshPermission(requestIfNeeded: request)
        switch gameNotifications.permission {
        case .allowed: notificationStatus = gameNotifications.error ?? "알림이 켜져 있습니다"
        case .denied: notificationStatus = "알림이 꺼져 있습니다. 시스템 설정에서 허용해 주세요."
        case .notDetermined: notificationStatus = "알림을 허용하면 모험 소식을 받을 수 있어요."
        }
    }
    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
    }
    func refreshBattleInvitations(force: Bool = false) async {
        guard syncClient.isSignedIn, !accountOperationInFlight, !preparingAppUpdate, !invitationPollInFlight,
              force || Date() >= nextInvitationPoll, let owner = syncClient.accountIdentifier else { return }
        invitationPollInFlight = true
        defer { invitationPollInFlight = false }
        do {
            let inbox = try await syncClient.fetchBattleInvitations()
            guard owner == syncClient.accountIdentifier, inbox.userId == owner, syncClient.isSignedIn else { return }
            battleInvitations = inbox.invitations; invitationOwnerID = inbox.userId
            await refreshPvpBattle()
            nextInvitationPoll = Date().addingTimeInterval(5)
            await gameNotifications.invitations(inbox.invitations, accountId: owner)
            await refreshNotificationPermission()
        } catch {
            nextInvitationPoll = Date().addingTimeInterval(30)
            if force { invitationMessage = "배틀 신청을 불러오지 못했습니다. 다시 시도해 주세요." }
        }
    }
    func refreshPvpBattle() async {
        guard syncClient.isSignedIn, !accountOperationInFlight, !pvpPollInFlight, !pvpBusy,
              let owner = syncClient.accountIdentifier else { return }
        pvpPollInFlight = true; defer { pvpPollInFlight = false }
        do {
            let result = try await syncClient.fetchPvpBattle()
            guard syncClient.accountIdentifier == owner, syncClient.isSignedIn else { return }
            pvpBattle = result?.id == dismissedPvpID && result?.isActive == false ? nil : result
            invitationOwnerID = owner; pvpMessage = nil
            if result?.isActive == false { await refreshSharedActivity() }
        } catch {
            if syncClient.accountIdentifier == owner {
                pvpMessage = "서버 연결을 확인하고 있습니다. 선택은 보존되며 다시 연결하면 복구합니다."
            }
        }
    }
    func submitPvpAction(_ action: PvpAction) async {
        guard !appUpdateBlocked, !preparingAppUpdate, !accountOperationInFlight, !pvpBusy,
              let battle = pvpBattle, battle.isActive, let owner = syncClient.accountIdentifier else { return }
        pvpBusy = true
        do {
            let result = try await syncClient.submitPvpAction(action, battleID: battle.id)
            if owner == syncClient.accountIdentifier { pvpBattle = result; pvpMessage = nil }
        } catch {
            if owner == syncClient.accountIdentifier { pvpMessage = "선택을 확인하지 못했습니다. 같은 요청으로 다시 확인합니다." }
        }
        pvpBusy = false
        await refreshPvpBattle()
    }
    func dismissPvpBattle() {
        guard let battle = pvpBattle, !battle.isActive else { return }
        dismissedPvpID = battle.id; pvpBattle = nil
    }
    func sendBattleInvitation(to recipient: UUID) async {
        guard !appUpdateBlocked, !preparingAppUpdate, !invitationBusy, !accountOperationInFlight, syncClient.isSignedIn,
              let owner = syncClient.accountIdentifier else { return }
        invitationBusy = true; defer { invitationBusy = false }
        let requestID = sendRequests[recipient] ?? UUID(); sendRequests[recipient] = requestID
        do {
            _ = try await syncClient.sendBattleInvitation(to: recipient, requestID: requestID)
            guard syncClient.accountIdentifier == owner else { return }
            sendRequests.removeValue(forKey: recipient); invitationMessage = "도전장을 보냈어요! 답장을 기다려 볼까요?"
            await refreshBattleInvitations(force: true)
        } catch {
            if syncClient.accountIdentifier == owner { invitationMessage = "신청하지 못했습니다. 상대 ID, 중복 신청 또는 이용 제한을 확인해 주세요. 재시도 시 같은 요청을 사용합니다." }
        }
    }
    func respondBattleInvitation(_ id: UUID, status: BattleInvitation.Status) async {
        guard !appUpdateBlocked, !preparingAppUpdate, !invitationBusy, !accountOperationInFlight, syncClient.isSignedIn,
              let owner = syncClient.accountIdentifier else { return }
        invitationBusy = true; defer { invitationBusy = false }
        do {
            _ = try await syncClient.respondBattleInvitation(id, status: status)
            guard syncClient.accountIdentifier == owner else { return }
            invitationMessage = status == .accepted ? "대전이 시작되었습니다. 통신대전에서 기술을 선택해 주세요." : "도전장을 정리했어요."
            await refreshBattleInvitations(force: true)
        } catch {
            if syncClient.accountIdentifier == owner { invitationMessage = "이미 처리되었거나 만료된 신청입니다. 목록을 다시 확인해 주세요." }
            await refreshBattleInvitations(force: true)
        }
    }
    private func openGameNotification(_ route: GameNotificationRoute) async {
        guard !preparingAppUpdate, syncClient.isSignedIn, syncClient.accountIdentifier == route.accountId else { return }
        let openID = UUID(); notificationOpenID = openID
        notificationMessage = "최신 모험 소식을 확인하고 있어요."
        // Never let a delayed request from another account overwrite this account's save.
        do {
            if route.kind == .invitation {
                let inbox = try await syncClient.fetchBattleInvitations()
                guard notificationOpenID == openID, syncClient.accountIdentifier == route.accountId, inbox.userId == route.accountId else { return }
                battleInvitations = inbox.invitations; invitationOwnerID = inbox.userId
            } else {
                guard !gameCommandInFlight, !accountOperationInFlight, !syncClient.hasPendingGameCommand else {
                    notificationMessage = "진행 중인 작업이 끝난 뒤 알림을 다시 열어 주세요."; return
                }
                if let state = try await syncClient.pollGameSave() {
                    guard notificationOpenID == openID, !preparingAppUpdate, syncClient.accountIdentifier == route.accountId, !gameCommandInFlight, !accountOperationInFlight else { return }
                    try adoptSharedState(state)
                }
            }
            guard notificationOpenID == openID, !preparingAppUpdate, syncClient.accountIdentifier == route.accountId else { return }
            notificationRoute = GameNotificationRoute(id: UUID().uuidString, kind: route.kind, accountId: route.accountId, targetId: route.targetId)
            notificationMessage = nil
        } catch {
            guard notificationOpenID == openID, syncClient.accountIdentifier == route.accountId else { return }
            notificationMessage = "최신 상태를 확인하지 못했습니다. 연결 후 다시 열어 주세요."
        }
    }
}
