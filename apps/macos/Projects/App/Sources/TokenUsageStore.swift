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
        var nearbyVisible: Bool?
    }

    @ObservationIgnored var pendingActivityAndBattleSaves = 0
    @ObservationIgnored private(set) var gameRevision: UInt64 = 0
    var game: TrainerGame {
        didSet {
            gameRevision &+= 1
            gameSubject.send(game)
            if nearbyStarted, game.tradeTrainer != oldValue.tradeTrainer { refreshNearbyPresence() }
            if isLocalOnly, game.rematchUnlocked != oldValue.rematchUnlocked || game.johtoRematchUnlocked() != oldValue.johtoRematchUnlocked() {
                queueRematchNotifications()
            }
        }
    }
    @ObservationIgnored private let gameSubject = PassthroughSubject<TrainerGame, Never>()
    /// Current game, then every change, like the former `@Published` `$game`. The app derives the login item and pet size from it.
    var gameChanges: AnyPublisher<TrainerGame, Never> { gameSubject.prepend(game).eraseToAnyPublisher() }
    var syncStatus: String?
    var connectionIssue: String?
    var guidePokemonID: UUID?
    static let guideKey = "first-pokemon-guide-id"
    var firstPokemonGuide: String? { game.pokemon.first { $0.id == guidePokemonID }?.name }
    var canChooseStarter: Bool {
        AdventureOnboardingPolicy.canStart(hasPokemon: !game.pokemon.isEmpty,
            busy: localSaveBlocked || onlineSession?.accountOperationInFlight == true || gameCommandInFlight || appUpdateBlocked || preparingAppUpdate,
            conflict: onlineSession?.hasSyncConflict == true, requiresReview: onlineSession?.requiresSaveReview == true)
    }
    func dismissFirstPokemonGuide() {
        guidePokemonID = nil
        defaults.removeObject(forKey: isLocalOnly ? "local-first-pokemon-guide-id" : Self.guideKey)
    }
    func dismissConnectionIssue() { connectionIssue = nil }
    func dismissBattleFeedback() { battleFeedback = nil }
    var rosterMaximumPokemonCount = TrainerGame.maximumPokemonCount
    var isAgentActive = false
    var accountMessage: String?

    var serverStoreOffers: [StoreOffer] = []
    var gameCommandInFlight = false
    var recoveryOptions: RecoveryItemOptions?
    var isLoadingRecoveryOptions = false
    var recoveryMessage: String?
    var gymEntranceOpponentID: UUID?
    var localBattleSteps: [LocalBattleStep] = [] {
        didSet {
            // A held growth notice goes out once the dialogue reaches it, or the dialogue is cleared.
            if Self.heldGrowth(in: oldValue) != Self.heldGrowth(in: localBattleSteps) { observeGrowthNotifications(game) }
        }
    }
    var evolutionBattleContext: [UUID: LocalBattleStep] = [:]

    var battleFeedback: String?
    let reader: LocalTokenUsageReader
    let readDesktopSample: () -> DesktopSample
    let tokenScan = TokenUsageScan()
    let defaults: UserDefaults
    // v0.1.0: the app runs offline; nothing creates an online session, so credentials and the outbox stay untouched.
    var onlineSession: OnlineGameSession?
    var isLocalOnly: Bool { onlineSession == nil }
    var online: (any OnlineViewState)? { onlineSession }
    @ObservationIgnored var prepareLocalSave: @Sendable (TrainerGame, LocalGameSaveStore) throws -> LocalGameSaveStore.PreparedSave = {
        try $1.prepareSave($0)
    }
    var localSave: LocalGameSaveStore?
    var localSaveBlocked = false
    /// Set at launch when a save or its backup is on disk but could not be opened.
    var savedAdventureUnreadable = false
    static let localOwner = UUID(uuidString: "DA6F4234-13BC-4F97-BC47-301001000001")!

    let analytics: any AnalyticsRecorder
    @ObservationIgnored var encounterDisplaySave: (id: UUID, task: Task<Void, Never>)?
    var displayTracker = AnalyticsDisplayTracker(game: TrainerGame())
    private var analyticsProfileIDAtLaunch: UUID?
    private let isAnalyticsQARun: Bool
    var tracksTokenGrowth: Bool {
        // After importing another profile, wait for launch to identify it before collecting or publishing its totals.
        analyticsProfileIDAtLaunch != nil && analyticsProfileIDAtLaunch == game.analyticsProfile?.id
    }
#if DEBUG
    static let localBattleLogger = Logger(subsystem: "com.pokeailday.macos", category: "LocalBattle")
#endif

    static let saveReportInterval: TimeInterval = 3_600
    var successfulSavesSinceReport = 0
    var lastSaveReport = Date()

    var preparingAppUpdate = false
    var appUpdateBlocked = false
    let notificationTransport: any GameNotificationTransport
    @ObservationIgnored lazy var gameNotifications: GameNotificationCoordinator = {
        let coordinator = GameNotificationCoordinator(transport: notificationTransport, defaults: defaults)
        // 2026-11-28: growth notices follow the battle dialogue, not the moment its result is saved.
        coordinator.holdsGrowth = { [weak self] kind, id, move in
            self.map { Self.heldGrowth(in: $0.localBattleSteps).contains(Self.growthKey(kind, id, move)) } ?? false
        }
        return coordinator
    }()
    /// Only local adventures publish a Trainer Card. Both services share the invitation budget.
    @ObservationIgnored private var nearbyStarted = false
    @ObservationIgnored private var nearbyVisible = true

    func setNearbyVisible(_ visible: Bool) {
        guard nearbyStarted, nearbyVisible != visible else { return }
        nearbyVisible = visible
        localTradeCenter.setDiscoverable(visible)
        localLinkBattleCenter.setDiscoverable(visible)
    }

    @ObservationIgnored private let invitationLimit = NearbyInvitationLimit()

    private func configureNearby() {
        let preferences = NearbyPreferences(defaults: defaults)
        localTradeCenter.preferences = preferences
        localLinkBattleCenter.preferences = preferences
        preferences.onChange = { [weak self] in
            self?.localTradeCenter.refreshAdvertising()
            self?.localLinkBattleCenter.refreshAdvertising()
        }
        preferences.onChange?()
        localTradeCenter.otherBusy = { [weak self] in
            guard let self else { return true }
            return !self.nearbyVisible || self.preparingAppUpdate || self.localLinkBattleCenter.blocksNewRequest
        }
        localLinkBattleCenter.otherBusy = { [weak self] in
            guard let self else { return true }
            return !self.nearbyVisible || self.preparingAppUpdate || self.localTradeCenter.blocksNewRequest
        }
    }

    private func refreshNearbyPresence() {
        localTradeCenter.listenForInvitations { [weak self] peer in
            self?.invitationLimit.admit(peer) ?? false
        }
        localLinkBattleCenter.listenForInvitations { [weak self] peer in
            self?.invitationLimit.admit(peer) ?? false
        }
    }

    @ObservationIgnored private lazy var localTradeCenter = makeTradeCenter()
    var tradeCenter: TradeCenter? { isLocalOnly ? localTradeCenter : nil }
    @ObservationIgnored private lazy var localLinkBattleCenter = makeLinkBattleCenter()
    var linkBattleCenter: LinkBattleCenter? { isLocalOnly ? localLinkBattleCenter : nil }
    /// Set once at launch by the app delegate (`GitHubPetCoordinator`).
    @ObservationIgnored var githubPet: (any GitHubPetViewState)?
    var notificationStatus = L10n.t("알림 권한 확인 중")
    var notificationRoute: GameNotificationRoute?
    /// A click on the app update notice: the app opens the panel and shows the update.
    @ObservationIgnored var onOpenAppUpdate: (() -> Void)?
    var notificationMessage: String?
    @ObservationIgnored var notificationTask: Task<Void, Never>?
    /// `app_quit` reason a quit path set just before terminating (spec 2026-12-21-first-activity-guide-and-quit-analytics).
    @ObservationIgnored var quitReason: String?
    @ObservationIgnored var rematchRetryTask: Task<Void, Never>?
    var appliedAgentTokens = 0
    private var migrationMarker: LegacySaveMigrationMarker?

    var nextAgentSaveRetry = Date.distantPast
    var confirmedAgentActive = false
    var desktopAppActive = false
    var desktopEncounterActivity = DesktopActivityTracker()
    var nextDesktopEncounterObservation = Date.distantPast
    var desktopEncounterSeconds = 0
    /// Moves only during the post-encounter cooldown, so the waiting screen redraws while the cooldown fills the gauge.
    var encounterClock = Date()
    @ObservationIgnored var agentActivityTask: Task<Void, Never>?
    static let gameKey = "trainer-game"

    init(defaults: UserDefaults = .standard, localSaveURL: URL? = nil, notificationTransport: (any GameNotificationTransport)? = nil,
         reader: LocalTokenUsageReader = LocalTokenUsageReader(), analytics: (any AnalyticsRecorder)? = nil,
         firstLaunchAnalyticsID: UUID? = nil, isQARun: Bool = false, readDesktopSample: (() -> DesktopSample)? = nil) {
        self.defaults = defaults
        self.analytics = analytics ?? DisabledAnalyticsRecorder()
        isAnalyticsQARun = isQARun
        self.reader = reader
        self.readDesktopSample = readDesktopSample ?? Self.systemDesktopSample
        self.notificationTransport = notificationTransport ?? SystemGameNotificationTransport()
        game = TrainerGame()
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
                game.performLocalCommand(.refreshLearning)
                var resumed = game
                var steps: [LocalBattleStep] = []
                resumed.performLocalCommand(.resumeFainted, onStep: { steps.append($0) })
                resumed.performLocalCommand(.resumeEntry, onStep: { steps.append($0) })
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
            if let profile = game.analyticsProfile {
                analyticsProfileIDAtLaunch = profile.id
                self.analytics.identify(profile)
            }
            var startup = Self.agentFolderProperties()
            startup["result"] = .string(connectionIssue == nil ? "ok" : "recoveredFromBackup")
            startup["firstUIPending"] = .bool(game.analyticsMilestoneID(key: AnalyticsTransition.firstUIKey) != nil)
            startup["kantoBadgeCount"] = .int(game.gymBadgeTier)
            if loaded == nil, let profile = game.analyticsProfile, profile.origin == .newAdventure {
                startup["webLinked"] = .bool(profile.id == initialAnalyticsID)
            }
            self.analytics.record(AnalyticsEvent(name: "startup_result", properties: startup))
            recordClears()
            guidePokemonID = AdventureOnboardingPolicy.guideID(storedID: defaults.string(forKey: "local-first-pokemon-guide-id"), ownedIDs: game.pokemon.map(\.id))
        } catch {
            localSaveBlocked = true
            savedAdventureUnreadable = localSave.map { FileManager.default.fileExists(atPath: $0.url.path) || FileManager.default.fileExists(atPath: $0.backupURL.path) } ?? false
            // Let a later launch retry migrating a save this launch could not open.
            if let marker = migrationMarker, marker.created { Keychain.delete(key: marker.key) }
            self.analytics.record(AnalyticsEvent(name: "startup_result",
                properties: Self.agentFolderProperties().merging(["result": .string("blocked"), "reason": .string(Self.saveFailureCode(error))]) { $1 }))
            switch error {
            case LocalGameSaveStore.Failure.unsupportedVersion, LocalGameSaveStore.Failure.unknownSaveKey:
                connectionIssue = L10n.t("더 새로운 앱에서 만든 저장본입니다. 최신 앱으로 열어 주세요. 원본은 보존했습니다.")
            case LocalGameSaveStore.Failure.onlineSave:
                connectionIssue = L10n.t("온라인 저장본은 로컬 모험으로 열 수 없습니다. 원본은 보존했습니다.")
            default:
                connectionIssue = L10n.t("로컬 저장을 열지 못했습니다. 원본을 보존했습니다. 저장 폴더와 접근 권한을 확인한 뒤 다시 시도해 주세요.")
            }
        }
    }

    /// Spec 2026-12-07-boss-clear-analytics and 2026-12-09-gym-badge-analytics: each Green/Red clear and Gym badge of
    /// the launch save is reported once per install; `previous*` are the values before a just-saved change.
    func recordClears(previousClears: [String]? = nil, previousBadges: [String]? = nil) {
        guard let profileID = analyticsProfileIDAtLaunch, profileID == game.analyticsProfile?.id,
              isLocalOnly, !game.serverAuthority, game.activitySyncVersion == 0,
              !(analytics is DisabledAnalyticsRecorder) else { return }
        reportOnce("boss_cleared", property: "boss", keyPrefix: "analytics-reported-boss-clears", profileID: profileID,
                   values: SpecialTrainer.allCases.filter(game.hasDefeated).map(\.rawValue), previous: previousClears)
        reportOnce("gym_badge_earned", property: "badge", keyPrefix: "analytics-reported-gym-badges", profileID: profileID,
                   values: game.earnedGymBadges.map(\.badge.rawValue), previous: previousBadges)
    }

    private func reportOnce(_ name: String, property: String, keyPrefix: String, profileID: UUID,
                            values: [String], previous: [String]?) {
        let key = "\(keyPrefix).\(profileID.uuidString)\(isAnalyticsQARun ? ".qa" : "")"
        var reported = Set(defaults.stringArray(forKey: key) ?? [])
        for value in values {
            guard reported.insert(value).inserted else { continue }
            analytics.record(AnalyticsEvent(name: name, properties: [
                property: .string(value),
                "backfilled": .bool(previous?.contains(value) ?? true),
            ]))
            defaults.set(reported.sorted(), forKey: key)
        }
    }

    deinit { agentActivityTask?.cancel(); notificationTask?.cancel(); rematchRetryTask?.cancel() }

    func start() {
        guard agentActivityTask == nil else { return }
        let reader = reader
        // Gives way to the user's own work. Any lower and a busy Mac starts the dance seconds late.
        agentActivityTask = Task.detached(priority: .medium) { [weak self] in
            while !Task.isCancelled {
                let activity = reader.readAgentActivity()
                await self?.applyAgentActivity(activity)
                try? await Task.sleep(for: .milliseconds(350))
            }
        }
        (notificationTransport as? SystemGameNotificationTransport)?.onOpen = { [weak self] id in
            guard let self else { return }
            if id == Self.appUpdateNoticeID { self.onOpenAppUpdate?() }
            else if !self.openFirstActivityNotice(id: id) { self.gameNotifications.open(id) }
        }
        gameNotifications.onOpen = { [weak self] route in Task { await self?.openGameNotification(route) } }
        if let onlineSession { onlineSession.start(); return }
        configureNearby()
        nearbyStarted = true
        setNearbyVisible(Self.canAdvertiseNearby())
        refreshNearbyPresence()
        gameNotifications.switchAccount(Self.localOwner)
        let initial = game
        notificationTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshNotificationPermission(request: true)
            await self.gameNotifications.observe(game: initial, accountId: Self.localOwner)
        }
    }

}
