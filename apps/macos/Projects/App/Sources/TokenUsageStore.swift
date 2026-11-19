import AppUpdates
import Combine
import Foundation
import AppKit
import CoreGraphics
import Darwin
import PetDomain
import PetPresentation
import TokenUsageTracking
import GameNotifications
#if DEBUG
import OSLog
#endif

@MainActor
@Observable
final class TokenUsageStore: TokenUsageViewState {
    struct DesktopSample {
        let bundleID: String?
        let idleSeconds: TimeInterval
        let sessionActive: Bool
        var claudeComputerUseActive = false
    }

    var game: TrainerGame { didSet { gameSubject.send(game) } }
    @ObservationIgnored private let gameSubject = PassthroughSubject<TrainerGame, Never>()
    /// Current game, then every change, like the former `@Published` `$game`. The app derives the login item and pet size from it.
    var gameChanges: AnyPublisher<TrainerGame, Never> { gameSubject.prepend(game).eraseToAnyPublisher() }
    var isSignedIn = false
    var hasSyncConflict = false
    var syncStatus: String?
    var connectionPhase: GameConnectionPhase = .local
    var connectionIssue: String?
    var guidePokemonID: UUID?
    static let guideKey = "first-pokemon-guide-id"
    var connectionRetryInFlight = false
    var firstPokemonGuide: String? { game.pokemon.first { $0.id == guidePokemonID }?.name }
    var canChooseStarter: Bool {
        AdventureOnboardingPolicy.canStart(hasPokemon: !game.pokemon.isEmpty,
            busy: localSaveBlocked || accountOperationInFlight || gameCommandInFlight || appUpdateBlocked || preparingAppUpdate,
            conflict: hasSyncConflict, requiresReview: isSignedIn && syncClient.requiresSaveReview)
    }
    func dismissFirstPokemonGuide() {
        guidePokemonID = nil
        defaults.removeObject(forKey: isLocalOnly ? "local-first-pokemon-guide-id" : Self.guideKey)
    }
    func dismissConnectionIssue() { connectionIssue = nil }
    var deviceSessions: [DeviceSessionSummary] = []
    var rosterMaximumPokemonCount = TrainerGame.maximumPokemonCount
    var isAgentActive = false
    var accountOperationInFlight = false
    var accountMessage: String?
    var battleControlledElsewhere: Bool {
        game.activitySyncVersion == 1 && game.battle != nil &&
        game.battleControlDeviceId?.lowercased() != syncClient.currentDeviceIdentifier.uuidString.lowercased()
    }

    var serverStoreOffers: [StoreOffer] = []
    var gameCommandInFlight = false
    var recoveryOptions: RecoveryItemOptions?
    var isLoadingRecoveryOptions = false
    var recoveryMessage: String?
    var gymEntranceOpponentID: UUID?
    var battlePresentation: BattlePresentation?
    var localBattleSteps: [LocalBattleStep] = []
    var evolutionBattleContext: [UUID: LocalBattleStep] = [:]

    var battleFeedback: String?
    var battlePresentationGate = BattlePlaybackGate()
    var nextLearningRefresh = Date.distantPast
    var recoveryRequestID = UUID()
    var encounterPolicy: (xp: Int, cooldown: TimeInterval)?
    let reader: LocalTokenUsageReader
    let readDesktopSample: () -> DesktopSample
    let tokenScan = TokenUsageScan()
    let defaults: UserDefaults
    // v0.1.0: keep online adapters dormant; never initialize credentials/outbox in local mode.
    let isLocalOnly = true
    var online: (any OnlineViewState)? { nil }
    @ObservationIgnored lazy var syncClient = GameSyncClient.shared
    var localSave: LocalGameSaveStore?
    var localSaveBlocked = false
    static let localOwner = UUID(uuidString: "DA6F4234-13BC-4F97-BC47-301001000001")!

    let analytics: any AnalyticsRecorder
    var displayTracker = AnalyticsDisplayTracker(game: TrainerGame())
    static let battleCommands: Set<String> = ["strike", "capture", "runAway", "useItem", "switchGym", "forfeitGym"]
#if DEBUG
    static let localBattleLogger = Logger(subsystem: "com.pokeailday.macos", category: "LocalBattle")
#endif

    static let saveReportInterval: TimeInterval = 3_600
    var successfulSavesSinceReport = 0
    var lastSaveReport = Date()

    var preparingAppUpdate = false
    var appUpdateBlocked = false
    private let notificationTransport: any GameNotificationTransport
    @ObservationIgnored lazy var gameNotifications = GameNotificationCoordinator(transport: notificationTransport, defaults: defaults)
    var notificationStatus = L10n.t("알림 권한 확인 중")
    var notificationRoute: GameNotificationRoute?
    var notificationMessage: String?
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
    @ObservationIgnored var notificationTask: Task<Void, Never>?
    var appliedAgentTokens = 0
    private var migrationMarker: LegacySaveMigrationMarker?

    var nextAgentSaveRetry = Date.distantPast
    var confirmedAgentActive = false
    var desktopAppActive = false
    var desktopEncounterActivity = DesktopActivityTracker()
    var nextDesktopEncounterObservation = Date.distantPast
    var desktopEncounterSeconds = 0
    @ObservationIgnored var agentActivityTask: Task<Void, Never>?
    @ObservationIgnored var refreshTask: Task<Void, Never>?
    var hasEstablishedTokenBaseline = false
    private var refreshCount = 0
    var activityOutbox: ActivityOutbox?
    var activityQueueFailure = false
    var activitySyncInFlight = false
    var latestActivitySources: [ActivitySourceSnapshot] = []
    var sharedAuthoritativeGame: TrainerGame?
    var confirmedEncounterEpoch: String?
    var epochBoundaryPending = false
    static let gameKey = "trainer-game"

    init(defaults: UserDefaults = .standard, localSaveURL: URL? = nil, notificationTransport: (any GameNotificationTransport)? = nil,
         reader: LocalTokenUsageReader = LocalTokenUsageReader(), analytics: (any AnalyticsRecorder)? = nil,
         firstLaunchAnalyticsID: UUID? = nil, isQARun: Bool = false, readDesktopSample: (() -> DesktopSample)? = nil) {
        self.defaults = defaults
        self.analytics = analytics ?? DisabledAnalyticsRecorder()
        self.reader = reader
        self.readDesktopSample = readDesktopSample ?? Self.systemDesktopSample
        self.notificationTransport = notificationTransport ?? SystemGameNotificationTransport()
        if isLocalOnly {
            game = TrainerGame()
            isSignedIn = false
            hasSyncConflict = false
            syncStatus = L10n.t("이 Mac에 저장하는 모험")
            serverStoreOffers = StoreCatalog.offers
            do {
                let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                let bundleID = Bundle.main.bundleIdentifier ?? "com.pokeailday.macos"
                let defaultProfileDirectory = bundleID == "com.pokeailday.macos" ? "PokeAIlday" : bundleID
                let profileDirectory = isQARun ? "\(defaultProfileDirectory)-QA" : defaultProfileDirectory
                // Plaintext saves migrate only on the first launch that claims this profile's marker; injected test URLs skip Keychain.
                let claimedMigration = localSaveURL == nil && !isQARun ? Self.claimLegacySaveMigration(profileDirectory: profileDirectory) : nil
                migrationMarker = claimedMigration
                let store = LocalGameSaveStore(url: localSaveURL ?? support.appendingPathComponent("\(profileDirectory)/local-v1/game.json"),
                                               cipher: LocalSaveKey.cipher, allowsLegacyPlaintext: claimedMigration?.allowsLegacyPlaintext ?? true)
                localSave = store
                let loaded = try store.load()
                if let loaded {
                    game = loaded.snapshot.game
                    game.performLocalCommand("refreshLearning")
                    var resumed = game
                    var steps: [LocalBattleStep] = []
                    resumed.performLocalCommand("resumeFainted", onStep: { steps.append($0) })
                    resumed.performLocalCommand("resumeEntry", onStep: { steps.append($0) })
                    if resumed != game {
                        try store.save(resumed)
                        game = resumed
                        localBattleSteps = steps
                    }
                    if loaded.recoveredFromBackup { connectionIssue = L10n.t("저장 파일을 읽지 못해 직전 정상 저장본을 자동으로 복구했습니다.") }
                }
                // Persist the profile before the first starter so a relaunch keeps the same analytics identity.
                let initialAnalyticsID = loaded == nil ? firstLaunchAnalyticsID : nil
                if game.assignAnalyticsProfileIfNeeded(id: initialAnalyticsID ?? UUID()) {
                    // Only a new adventure has a first UI still ahead of it.
                    if game.analyticsProfile?.origin == .newAdventure { game.registerAnalyticsMilestone(key: AnalyticsTransition.firstUIKey) }
                    try store.save(game)
                }
                displayTracker = AnalyticsDisplayTracker(game: game)
                if let profile = game.analyticsProfile { self.analytics.identify(profile) }
                self.analytics.record(AnalyticsEvent(name: "startup_result",
                    properties: ["result": .string(connectionIssue == nil ? "ok" : "recoveredFromBackup")]))
                guidePokemonID = AdventureOnboardingPolicy.guideID(storedID: defaults.string(forKey: "local-first-pokemon-guide-id"), ownedIDs: game.pokemon.map(\.id))
            } catch {
                localSaveBlocked = true
                // Let a later launch retry migrating a save this launch could not open.
                if let marker = migrationMarker, marker.created { Keychain.delete(key: marker.key) }
                self.analytics.record(AnalyticsEvent(name: "startup_result",
                    properties: ["result": .string("blocked"), "reason": .string(Self.saveFailureCode(error))]))
                switch error {
                case LocalGameSaveStore.Failure.unsupportedVersion, LocalGameSaveStore.Failure.unknownSaveKey:
                    connectionIssue = L10n.t("더 새로운 앱에서 만든 저장본입니다. 최신 앱으로 열어 주세요. 원본은 보존했습니다.")
                case LocalGameSaveStore.Failure.onlineSave:
                    connectionIssue = L10n.t("온라인 저장본은 로컬 모험으로 열 수 없습니다. 원본은 보존했습니다.")
                default:
                    connectionIssue = L10n.t("로컬 저장을 열지 못했습니다. 원본을 보존했습니다. 저장 폴더와 접근 권한을 확인한 뒤 다시 시도해 주세요.")
                }
            }
            return
        }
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
            syncStatus = L10n.t("활동 전송 큐를 열지 못했습니다. 저장 공간과 접근 권한을 확인해 주세요")
        }
    }

    deinit { agentActivityTask?.cancel(); refreshTask?.cancel(); notificationTask?.cancel() }

    func start() {
        guard agentActivityTask == nil else { return }
        let reader = reader
        agentActivityTask = Task.detached(priority: .userInitiated) { [weak self] in
            while !Task.isCancelled {
                let activity = reader.readAgentActivity()
                await self?.applyAgentActivity(activity)
                try? await Task.sleep(for: .milliseconds(350))
            }
        }
        (notificationTransport as? SystemGameNotificationTransport)?.onOpen = { [weak self] id in self?.gameNotifications.open(id) }
        gameNotifications.onOpen = { [weak self] route in Task { await self?.openGameNotification(route) } }
        if isLocalOnly {
            gameNotifications.switchAccount(Self.localOwner)
            let initial = game
            notificationTask = Task { [weak self] in
                guard let self else { return }
                await self.refreshNotificationPermission(request: true)
                await self.gameNotifications.observe(game: initial, accountId: Self.localOwner)
            }
            return
        }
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

}
