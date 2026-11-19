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

    private(set) var game: TrainerGame { didSet { gameSubject.send(game) } }
    @ObservationIgnored private let gameSubject = PassthroughSubject<TrainerGame, Never>()
    /// Current game, then every change, like the former `@Published` `$game`. The app derives the login item and pet size from it.
    var gameChanges: AnyPublisher<TrainerGame, Never> { gameSubject.prepend(game).eraseToAnyPublisher() }
    private(set) var isSignedIn = false
    private(set) var hasSyncConflict = false
    private(set) var syncStatus: String?
    private(set) var connectionPhase: GameConnectionPhase = .local
    private(set) var connectionIssue: String?
    private var guidePokemonID: UUID?
    private static let guideKey = "first-pokemon-guide-id"
    private var connectionRetryInFlight = false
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
    private(set) var deviceSessions: [DeviceSessionSummary] = []
    private(set) var rosterMaximumPokemonCount = TrainerGame.maximumPokemonCount
    private(set) var isAgentActive = false
    private(set) var accountOperationInFlight = false
    private(set) var accountMessage: String?
    var battleControlledElsewhere: Bool {
        game.activitySyncVersion == 1 && game.battle != nil &&
        game.battleControlDeviceId?.lowercased() != syncClient.currentDeviceIdentifier.uuidString.lowercased()
    }
    func takeBattleControl() { performGameCommand("takeControl") }

    func endAccountSession(deletingAccount: Bool) async {
        guard !isLocalOnly else { return }
        guard !accountOperationInFlight, !gameCommandInFlight else { return }
        accountOperationInFlight = true
        defer { accountOperationInFlight = false }
        do {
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
            accountMessage = deletingAccount ? L10n.t("회원탈퇴가 완료되었습니다.") : L10n.t("로그아웃했습니다. 펫은 이 Mac에 남아 있습니다.")
            refreshSyncPresentation()
        } catch {
            accountMessage = L10n.t("처리하지 못했습니다. 서버 연결을 확인하고 다시 시도해 주세요.")
            refreshSyncPresentation()
        }
    }
    private(set) var serverStoreOffers: [StoreOffer] = []
    private(set) var gameCommandInFlight = false
    private(set) var recoveryOptions: RecoveryItemOptions?
    private(set) var isLoadingRecoveryOptions = false
    private(set) var recoveryMessage: String?
    func acknowledgeGymEntrance(_ id: UUID) {
        if gymEntranceOpponentID == id { gymEntranceOpponentID = nil }
    }
    private(set) var gymEntranceOpponentID: UUID?
    private(set) var battlePresentation: BattlePresentation?
    private(set) var localBattleSteps: [LocalBattleStep] = []
    private var evolutionBattleContext: [UUID: LocalBattleStep] = [:]

    func advanceLocalBattleDialogue() {
        guard let step = localBattleSteps.first, step.learningMove == nil else { return }
        if let id = step.experienceRecipient?.id,
           game.pokemon.contains(where: { $0.id == id && $0.progression.pendingEvolution != nil }) {
            evolutionBattleContext[id] = step
        }
        localBattleSteps.removeFirst()
        if localBattleSteps.isEmpty { battleFeedback = nil }
    }
    func chooseBattleLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {
        guard isLocalOnly, !localSaveBlocked, !preparingAppUpdate, !appUpdateBlocked, !gameCommandInFlight,
              let step = localBattleSteps.first, let learningMove = step.learningMove, learningMove.moveId == moveID,
              step.experienceRecipient?.id == pokemonID, let localSave,
              let previous = game.pokemon.first(where: { $0.id == pokemonID }) else { return }
        var next = game
        next.chooseLocalMove(pokemonID: pokemonID, moveID: moveID, slot: slot, afterDefeating: step.opponent.id)
        guard next != game, var updated = next.pokemon.first(where: { $0.id == pokemonID }) else { return }
        do {
            try localSave.save(next)
            recordSaveResult(nil)
            var original = previous
            original.restoreTemporaryBattleForm(); updated.restoreTemporaryBattleForm()
            let pages = slot == -1
                ? [L10n.t("{pokemon|은/는}\n{move|을/를} 배우지 않았다!", ["pokemon": PokemonDisplayName.name(of: updated), "move": MoveDisplayName.name(for: learningMove)])]
                : MoveLearningReceipt.messages(pokemon: PokemonDisplayName.name(of: updated), previous: original.moves, current: updated.moves)
            // Keep the choice visible until saving succeeds; only then publish result pages.
            var displayedRecipient = step.experienceRecipient ?? updated
            displayedRecipient.moves = updated.moves
            displayedRecipient.learning = updated.learning
            let receipts = pages.map { message in
                LocalBattleStep(player: step.player, opponent: step.opponent, message: message, gymID: step.gymID,
                    experienceRecipient: displayedRecipient, experienceDisplayLevel: step.experienceDisplayLevel, followsEvolution: step.followsEvolution)
            }
            localBattleSteps.replaceSubrange(0...0, with: receipts)
            game = next
            connectionIssue = nil
        } catch {
            recordSaveResult(error)
            connectionIssue = L10n.t("기술 선택을 저장하지 못했습니다. 저장 공간과 폴더 접근 권한을 확인한 뒤 다시 시도해 주세요.")
        }
    }
    private(set) var battleFeedback: String?
    private var battlePresentationGate = BattlePlaybackGate()
    private var nextLearningRefresh = Date.distantPast
    func refreshLearnedMoves() { performGameCommand("refreshLearning") }
    func chooseLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {
        guard canPresentMoveLearning, !gameCommandInFlight, !preparingAppUpdate, !appUpdateBlocked else { return }
        if isLocalOnly {
            changeLocal({ $0.chooseLocalMove(pokemonID: pokemonID, moveID: moveID, slot: slot, betweenTurns: true) }, command: "learnMove")
            return
        }
        if !game.serverAuthority {
            game.chooseLocalMove(pokemonID: pokemonID, moveID: moveID, slot: slot)
            save()
            return
        }
        performGameCommand("learnMove", item: String(moveID), pokemonID: pokemonID, moveSlot: slot)
    }
    func teachMachine(_ item: InventoryItem, pokemonID: UUID, replacing slot: Int) -> Bool {
        guard isLocalOnly, game.battle == nil, canPresentMoveLearning, !gameCommandInFlight else { return false }
        return changeLocal({ _ = $0.teachMachine(item, to: pokemonID, replacing: slot) }) == .saved
    }
    func acknowledgeBattlePresentation(_ id: UUID) {
        if battlePresentation?.id == id { battlePresentation = nil }
    }
    private var recoveryRequestID = UUID()
    private var encounterPolicy: (xp: Int, cooldown: TimeInterval)?
    private let reader: LocalTokenUsageReader
    private let readDesktopSample: () -> DesktopSample
    private let tokenScan = TokenUsageScan()
    private let defaults: UserDefaults
    // v0.1.0: keep online adapters dormant; never initialize credentials/outbox in local mode.
    let isLocalOnly = true
    @ObservationIgnored private lazy var syncClient = GameSyncClient.shared
    private var localSave: LocalGameSaveStore?
    private var localSaveBlocked = false
    private static let localOwner = UUID(uuidString: "DA6F4234-13BC-4F97-BC47-301001000001")!

    private let analytics: any AnalyticsRecorder
    private var displayTracker = AnalyticsDisplayTracker(game: TrainerGame())
    private static let battleCommands: Set<String> = ["strike", "capture", "runAway", "useItem", "switchGym", "forfeitGym"]
#if DEBUG
    private static let localBattleLogger = Logger(subsystem: "com.pokeailday.macos", category: "LocalBattle")
#endif

    func recordAppEvent(_ event: AnalyticsEvent) { analytics.record(event) }
    func recordDisplay(_ display: AnalyticsDisplay) {
        guard isLocalOnly else { return }
        let items = displayTracker.resolve(display, game: game)
        let keys = items.compactMap { item -> String? in if case let .marker(key, _) = item { return key }; return nil }
        let consumed = consumeAnalyticsMarkers(keys)
        for item in items {
            switch item {
            case let .event(event): analytics.record(event)
            case let .marker(key, event): if let id = consumed[key] { analytics.record(event(id)) }
            }
        }
    }

    /// Removes first-display markers with one save; returns only the markers that were saved as removed.
    private func consumeAnalyticsMarkers(_ keys: [String]) -> [String: UUID] {
        guard !keys.isEmpty, !localSaveBlocked, !preparingAppUpdate, !appUpdateBlocked, let localSave else { return [:] }
        var next = game
        var consumed: [String: UUID] = [:]
        for key in keys { consumed[key] = next.consumeAnalyticsMilestone(key: key) }
        guard !consumed.isEmpty else { return [:] }
        do {
            try localSave.save(next)
            recordSaveResult(nil)
            game = next
            return consumed
        } catch {
            recordSaveResult(error)
            return [:]
        }
    }

    private static let saveReportInterval: TimeInterval = 3_600
    private var successfulSavesSinceReport = 0
    private var lastSaveReport = Date()

    /// `command` names a user command (nil for background activity); `steps` are the battle steps it produced.
    /// Analytics events are derived before the save, so milestone IDs persist with it, and recorded only after it succeeds.
    private enum LocalChangeResult { case saved, unchanged, notAttempted, failed }

    @discardableResult
    private func changeLocal(_ change: (inout TrainerGame) -> Void, command: String? = nil,
                             duringBattleDialogue: Bool = false,
                             steps: () -> [LocalBattleStep] = { [] }) -> LocalChangeResult {
        guard duringBattleDialogue || localBattleSteps.isEmpty, !localSaveBlocked, !preparingAppUpdate, !appUpdateBlocked, let localSave else { return .notAttempted }
        var next = game
        change(&next)
        guard next != game else { return .unchanged }
        let events = AnalyticsTransition.prepare(previous: game, next: &next, command: command, steps: steps())
        do {
            try localSave.save(next)
            recordSaveResult(nil)
            connectionIssue = nil
            game = next
            observeGrowthNotifications(next)
            events.forEach(analytics.record)
            return .saved
        } catch {
            recordSaveResult(error)
            connectionIssue = L10n.t("모험을 저장하지 못했습니다. 저장 공간과 폴더 접근 권한을 확인해 주세요. 변경은 적용하지 않았습니다.")
            return .failed
        }
    }

    /// Failures are reported at once; successes are batched hourly so background saves do not flood analytics.
    private func recordSaveResult(_ error: Error?) {
        if let error {
            analytics.record(AnalyticsEvent(name: "save_result",
                properties: ["result": .string(Self.saveFailureCode(error)), "count": .int(1)]))
            return
        }
        successfulSavesSinceReport += 1
        guard Date().timeIntervalSince(lastSaveReport) >= Self.saveReportInterval else { return }
        analytics.record(AnalyticsEvent(name: "save_result",
            properties: ["result": .string("ok"), "count": .int(successfulSavesSinceReport)]))
        successfulSavesSinceReport = 0
        lastSaveReport = Date()
    }

    private static func saveFailureCode(_ error: Error) -> String {
        switch error {
        case LocalGameSaveStore.Failure.unsupportedVersion, LocalGameSaveStore.Failure.unknownSaveKey: return "unsupportedVersion"
        case is LocalGameSaveStore.Failure, is EncodingError: return "encodeFailed"
        default: return "writeFailed"
        }
    }

    func retryLocalSave() {
        guard isLocalOnly, !gameCommandInFlight, let localSave else { return }
        do {
            if localSaveBlocked {
                guard let loaded = try localSave.load() else {
                    connectionIssue = L10n.t("저장본을 찾지 못했습니다. 저장 폴더를 확인한 뒤 다시 시도해 주세요.")
                    return
                }
                var resumed = loaded.snapshot.game
                resumed.performLocalCommand("refreshLearning")
                var steps: [LocalBattleStep] = []
                resumed.performLocalCommand("resumeFainted", onStep: { steps.append($0) })
                resumed.performLocalCommand("resumeEntry", onStep: { steps.append($0) })
                try localSave.save(resumed)
                game = resumed
                localBattleSteps = steps
                localSaveBlocked = false
            } else {
                try localSave.save(game)
            }
            connectionIssue = nil
            accountMessage = L10n.t("모험을 안전하게 저장했습니다.")
        } catch {
            connectionIssue = L10n.t("저장 상태를 확인하지 못했습니다. 저장 공간과 폴더 접근 권한을 확인한 뒤 다시 시도해 주세요.")
        }
    }

    func exportLocalSave() {
        guard isLocalOnly, !localSaveBlocked, let localSave else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "PokeAIlday-local-backup.pokeaildaysave"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try localSave.encode(game).write(to: url, options: .atomic)
            accountMessage = L10n.t("백업을 내보냈습니다.")
        } catch { accountMessage = L10n.t("백업을 내보내지 못했습니다. 저장 위치를 확인해 주세요.") }
    }

    func importLocalSave() {
        guard isLocalOnly, let localSave, game.battle == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let restored = try localSave.decodeBackup(Data(contentsOf: url)).game
            let baseline = reader.readAgentActivity().confirmedTokens
            try localSave.restore(restored)
            appliedAgentTokens = baseline
            desktopEncounterActivity.reset()
            desktopEncounterSeconds = 0
            localSaveBlocked = false
            connectionIssue = nil
            game = restored
            hasEstablishedTokenBaseline = true
            dismissFirstPokemonGuide()
            accountMessage = L10n.t("백업을 복원했습니다.")
        } catch { accountMessage = L10n.t("호환되는 로컬 백업이 아닙니다. 현재 모험은 그대로 유지했습니다.") }
    }
    private var preparingAppUpdate = false
    private var appUpdateBlocked = false
    func setAppUpdateBlocked(_ blocked: Bool) { appUpdateBlocked = blocked }
    private let notificationTransport: any GameNotificationTransport
    @ObservationIgnored private lazy var gameNotifications = GameNotificationCoordinator(transport: notificationTransport, defaults: defaults)
    private(set) var notificationStatus = L10n.t("알림 권한 확인 중")
    private(set) var notificationRoute: GameNotificationRoute?
    private(set) var notificationMessage: String?
    private(set) var battleInvitations: [BattleInvitation] = []
    private(set) var pvpBattle: PvpBattle?
    private(set) var pvpBusy = false
    private(set) var pvpMessage: String?
    private var pvpPollInFlight = false
    private var dismissedPvpID: UUID?
    private(set) var invitationOwnerID: UUID?
    private(set) var invitationBusy = false
    private(set) var invitationMessage: String?
    private var invitationPollInFlight = false
    private var nextInvitationPoll = Date.distantPast
    private var sendRequests: [UUID: UUID] = [:]
    private var notificationOpenID = UUID()
    @ObservationIgnored private var notificationTask: Task<Void, Never>?
    private var appliedAgentTokens = 0
    private var migrationMarker: LegacySaveMigrationMarker?

    struct LegacySaveMigrationMarker { let key: String; let allowsLegacyPlaintext: Bool; let created: Bool }

    /// Keychain add-only claim: no read prompt after ad-hoc re-signing. A Keychain failure keeps migration open
    /// rather than locking a real legacy player out of their adventure.
    private static func claimLegacySaveMigration(profileDirectory: String) -> LegacySaveMigrationMarker {
        let key = "local-save-sealed-v1.\(profileDirectory)"
        guard let created = try? Keychain.addIfAbsent("1", key: key) else {
            return LegacySaveMigrationMarker(key: key, allowsLegacyPlaintext: true, created: false)
        }
        return LegacySaveMigrationMarker(key: key, allowsLegacyPlaintext: created, created: created)
    }
    private var nextAgentSaveRetry = Date.distantPast
    private var confirmedAgentActive = false
    private var desktopAppActive = false
    private var desktopEncounterActivity = DesktopActivityTracker()
    private var nextDesktopEncounterObservation = Date.distantPast
    private var desktopEncounterSeconds = 0
    @ObservationIgnored private var agentActivityTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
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

    func prepareStarter(_ species: String) async {
        guard canChooseStarter else { return }
        guard isLocalOnly else { chooseStarter(species); return }
        gameCommandInFlight = true
        defer { gameCommandInFlight = false }
        let reader = reader
        let baseline = await Task.detached(priority: .userInitiated) {
            reader.readAgentActivity().confirmedTokens
        }.value
        guard game.pokemon.isEmpty else { return }
        let result = changeLocal { $0.chooseLocalStarter(species, tokenBaseline: 0) }
        if result == .saved { appliedAgentTokens = baseline }
        guidePokemonID = game.activeID
        defaults.set(game.activeID?.uuidString, forKey: "local-first-pokemon-guide-id")
    }

    func chooseStarter(_ species: String) {
        guard canChooseStarter else { return }
        if isLocalOnly {
            // Selection is the start of growth, not launch or time spent browsing starters.
            let baseline = reader.readAgentActivity().confirmedTokens
            let result = changeLocal { $0.chooseLocalStarter(species, tokenBaseline: 0) }
            if result == .saved { appliedAgentTokens = baseline }
            guidePokemonID = game.activeID
            defaults.set(game.activeID?.uuidString, forKey: "local-first-pokemon-guide-id")
            return
        }
        game.chooseStarter(species)
        if let pokemon = game.active {
            guidePokemonID = pokemon.id
            defaults.set(pokemon.id.uuidString, forKey: Self.guideKey)
        }
        save(); refresh()
    }
    func chooseActive(_ id: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if isLocalOnly { changeLocal({ $0.chooseActive(id) }, command: "chooseActive"); return }
        if game.activitySyncVersion == 1 { performGameCommand("chooseActive", pokemonID: id); return }
        game.chooseActive(id); save()
    }
    func swapPokemon(_ first: UUID, _ second: UUID) {
        // Order is a local-save detail with no analytics action; server adventures have no reorder command yet.
        guard isLocalOnly, !preparingAppUpdate, !appUpdateBlocked else { return }
        changeLocal { $0.swapPokemon(first, second) }
    }
    func changeStorage(_ change: (inout TrainerGame) -> StorageRejection?) -> StorageRejection? {
        guard isLocalOnly, !preparingAppUpdate, !appUpdateBlocked else { return .notSaved }
        var probe = game
        if let rejection = change(&probe) { return rejection }
        switch changeLocal({ _ = change(&$0) }) {
        case .saved, .unchanged: return nil
        case .notAttempted, .failed: return .notSaved
        }
    }
    func renamePokemon(_ id: UUID, to nickname: String) -> StorageRejection? {
        changeStorage { $0.renamePokemon(id, to: nickname) }
    }
    func dismissNicknameOffer() {
        guard isLocalOnly, game.nicknameOfferID != nil else { return }
        changeLocal { $0.dismissNicknameOffer() }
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
        if isLocalOnly { changeLocal({ $0.resolveVictory(capture: capture) }, command: "resolveVictory"); return }
        guard game.activitySyncVersion != 1 else { return }
        game.resolveVictory(capture: capture); save()
    }
    /// Server commands buy one at a time; the shop caps the quantity at 1 there.
    func purchase(_ item: InventoryItem, quantity: Int) { performGameCommand("purchase", item: item.rawValue, quantity: isLocalOnly ? quantity : 1) }
    func useItem(_ item: InventoryItem, moveSlot: Int?) { performGameCommand("useItem", item: item.rawValue, moveSlot: moveSlot) }
    func useItem(_ item: InventoryItem, on pokemonID: UUID, moveSlot: Int?) {
        performGameCommand("useItem", item: item.rawValue, pokemonID: pokemonID, moveSlot: moveSlot)
    }

    func loadRecoveryOptions(for item: InventoryItem) async {
        if isLocalOnly {
            if recoveryOptions?.item != item.rawValue { recoveryMessage = nil }
            recoveryOptions = RecoveryItemOptions.local(item: item, game: game)
            return
        }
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
            recoveryMessage = L10n.t("사용 가능 여부를 확인하지 못했습니다. 로그인과 연결을 확인한 뒤 다시 시도해 주세요.")
        }
    }
    func throwBall(_ ball: InventoryItem) { performGameCommand("capture", item: ball.rawValue) }
    func usePotion() { useItem(.potion, moveSlot: nil) }
    func useEther() { useItem(.ether, moveSlot: nil) }
    func freeRest() { performGameCommand("rest") }
    func acceptPendingEvolution(of pokemonID: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if isLocalOnly {
            // The scene plays right after the level-up lines, while the rest of the turn is still queued.
            let previous = game.pokemon.first { $0.id == pokemonID }
            changeLocal({ $0.acceptEvolution(of: pokemonID) }, command: "acceptEvolution", duringBattleDialogue: true)
            if let previous, let evolved = game.pokemon.first(where: { $0.id == pokemonID }), evolved.name != previous.name {
                var steps = localBattleSteps.map { $0.showing(evolved: evolved, from: previous) }
                if let context = evolutionBattleContext.removeValue(forKey: pokemonID), game.battle != nil || !steps.isEmpty {
                    let scene = context.showing(evolved: evolved, from: previous)
                    var recipient = evolved
                    recipient.restoreTemporaryBattleForm()
                    let offers = (recipient.learning?.pending ?? []).map { move in
                        LocalBattleStep(player: scene.player, opponent: scene.opponent,
                            message: LearningText.invitation(pokemon: PokemonDisplayName.name(of: recipient), move: MoveDisplayName.name(for: move)),
                            gymID: scene.gymID, experienceRecipient: recipient, learningMove: move, followsEvolution: true)
                    }
                    steps.insert(contentsOf: offers, at: 0)
                }
                localBattleSteps = steps
            }
            return
        }
        // Server commands only know the active Pokémon.
        guard pokemonID == game.activeID else { return }
        if game.activitySyncVersion == 1 { performGameCommand("acceptEvolution"); return }
        game.acceptEvolution()
        save()
        if game.serverAuthority { performGameCommand("refreshLearning") }
    }
    func cancelPendingEvolution(of pokemonID: UUID) {
        guard !preparingAppUpdate, !appUpdateBlocked else { return }
        if isLocalOnly {
            if changeLocal({ $0.cancelEvolution(of: pokemonID) }, command: "cancelEvolution", duringBattleDialogue: true) == .saved {
                evolutionBattleContext.removeValue(forKey: pokemonID)
            }
            return
        }
        guard pokemonID == game.activeID else { return }
        if game.activitySyncVersion == 1 { performGameCommand("cancelEvolution"); return }
        game.cancelEvolution(); save()
    }

    func resolveSyncConflict(useServer: Bool) {
        guard !isLocalOnly else { return }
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
        if isLocalOnly { changeLocal({ $0.resolveRosterRelease(releasing: id) }, command: "release"); return }
        if game.serverAuthority { performGameCommand("release", pokemonID: id); return }
        game.resolveRosterRelease(releasing: id, maximumPokemonCount: rosterMaximumPokemonCount)
        save()
    }

    func signInAndSync() async {
        guard !isLocalOnly else { return }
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
        guard !isLocalOnly else { return }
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
        guard !isLocalOnly else { return }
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
        guard !isLocalOnly else { return }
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
        guard !isLocalOnly else { return }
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
        guard !isLocalOnly else { return }
        do {
            if id == syncClient.currentDeviceIdentifier { try activityOutbox?.suspendCollection() }
            try await syncClient.revokeDeviceSession(id)
            deviceSessions.removeAll { $0.id == id }
        } catch {
            syncClient.reportDeviceSessionFailure()
        }
        refreshSyncPresentation()
    }

    private func applyAgentActivity(_ activity: AgentActivityObservation) {
        guard !Task.isCancelled, !preparingAppUpdate else { return }
        confirmedAgentActive = activity.isActive
        defer { publishPetActivity() }
        let now = Date()
        if isLocalOnly {
            if activity.confirmedTokens > appliedAgentTokens {
                desktopEncounterActivity.pauseAccrualForCLI(now: now)
                desktopEncounterSeconds = 0
            }
            if now >= nextDesktopEncounterObservation {
                nextDesktopEncounterObservation = now.addingTimeInterval(2)
                let sample = readDesktopSample()
                observeDesktopEncounterActivity(bundleID: sample.bundleID, idleSeconds: sample.idleSeconds,
                    sessionActive: sample.sessionActive, claudeComputerUseActive: sample.claudeComputerUseActive, now: now)
            }
        }
        guard isLocalOnly, game.activeID != nil, activity.confirmedTokens > appliedAgentTokens,
              now >= nextAgentSaveRetry else { return }
        let delta = activity.confirmedTokens - appliedAgentTokens
        let previousEncounter = game.pendingEncounter?.pokemon.id
        let result = changeLocal { next in
            let baseline = max(0, next.processedTokens)
            if next.processedTokens < 0 { next.establishTokenBaseline(baseline, resetsGrowth: false) }
            _ = next.applyTokens(baseline + min(delta, Int.max - baseline), now: now)
        }
        if result == .saved || result == .unchanged { appliedAgentTokens = activity.confirmedTokens }
        if result == .failed { nextAgentSaveRetry = Date().addingTimeInterval(2) }
        if let id = game.pendingEncounter?.pokemon.id, id != previousEncounter { showEncounterNotification(id: id) }
    }

    private static func systemDesktopSample() -> DesktopSample {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let active = session?[kCGSessionOnConsoleKey as String] as? Bool == true
            && session?["CGSSessionScreenIsLocked"] as? Bool != true
            && CGDisplayIsAsleep(CGMainDisplayID()) == 0
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
        return DesktopSample(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            idleSeconds: idle, sessionActive: active, claudeComputerUseActive: active && hasClaudeComputerUseHelper())
    }

    private static func hasClaudeComputerUseHelper() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").contains { app in
            guard let bundle = app.bundleURL?.resolvingSymlinksInPath() else { return false }
            let expectedPath = bundle.appendingPathComponent("Contents/Helpers/app-cu-helper").path
            let parent = app.processIdentifier
            let capacity = Int(proc_listchildpids(parent, nil, 0))
            guard capacity > 0 else { return false }
            var children = [pid_t](repeating: 0, count: capacity)
            let count = children.withUnsafeMutableBytes { proc_listchildpids(parent, $0.baseAddress, Int32($0.count)) }
            guard count > 0 else { return false }
            return children.prefix(Int(count)).contains { child in
                guard child > 0 else { return false }
                var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
                let length = path.withUnsafeMutableBytes { proc_pidpath(child, $0.baseAddress, UInt32($0.count)) }
                return length > 0 && String(cString: path) == expectedPath
            }
        }
    }

    func observeDesktopEncounterActivity(bundleID: String?, idleSeconds: TimeInterval, sessionActive: Bool,
                                         cliObserved: Bool = false, claudeComputerUseActive: Bool = false, now: Date) {
        let canObserveDesktop = isLocalOnly && game.activeID != nil && !preparingAppUpdate && !appUpdateBlocked
        desktopAppActive = canObserveDesktop && sessionActive && (
            claudeComputerUseActive || DesktopActivityTracker.isActive(bundleID: bundleID, idleSeconds: idleSeconds, sessionActive: true)
        )
        publishPetActivity()
        let eligible = canObserveDesktop && game.pendingEncounter == nil && game.battle == nil
            && game.pendingCapturedPokemon == nil && localBattleSteps.isEmpty && !localSaveBlocked
        desktopEncounterActivity.observe(bundleID: bundleID, idleSeconds: idleSeconds, sessionActive: sessionActive && eligible,
                                         cliObserved: cliObserved, now: now)
        guard eligible, !cliObserved else { desktopEncounterSeconds = 0; return }
        desktopEncounterSeconds = min(30, desktopEncounterSeconds + desktopEncounterActivity.consumeSeconds())
        guard desktopEncounterSeconds > 0, now >= nextAgentSaveRetry,
              desktopEncounterSeconds >= 10 || !desktopEncounterActivity.isActive else { return }
        let seconds = desktopEncounterSeconds
        let result = changeLocal { $0.applyDesktopEncounterActivity(seconds: seconds, now: now) }
        if result == .saved || result == .unchanged { desktopEncounterSeconds = 0 }
        if result == .failed { nextAgentSaveRetry = now.addingTimeInterval(2) }
        if result == .saved, let id = game.pendingEncounter?.pokemon.id { showEncounterNotification(id: id) }
    }

    private func publishPetActivity() {
        let active = confirmedAgentActive || desktopAppActive
        if active != isAgentActive { isAgentActive = active }
    }

    private func refresh() {
        guard !isLocalOnly, !preparingAppUpdate, !tokenScan.isRunning else { return }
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
        guard !localSaveBlocked, !appUpdateBlocked, localBattleSteps.isEmpty else { return }
        latestActivitySources = observation.activitySources
        if game.activitySyncVersion == 1 {
            if syncClient.isSignedIn, !accountOperationInFlight, !syncClient.hasPendingConflict, let accountId = syncClient.accountIdentifier {
                do {
                    guard let activityOutbox else { activityQueueFailure = true; refreshSyncPresentation(); return }
                    _ = try activityOutbox.observe(accountId: accountId, sources: observation.activitySources, epochId: observedEpochId)
                    activityQueueFailure = false
                    updateActivityPreview(accountId: accountId)
                } catch {
                    activityQueueFailure = true
                    syncStatus = L10n.t("활동을 저장하지 못했습니다. 저장 공간을 확인해 주세요")
                }
            }
            return
        }
        guard !gameCommandInFlight, !accountOperationInFlight else { return }
        if !hasEstablishedTokenBaseline {
            hasEstablishedTokenBaseline = true
            let resetsGrowth = !UserDefaults.standard.bool(forKey: "tokenGrowthPolicyV2")
            game.establishTokenBaseline(observation.snapshot.totalTokens, resetsGrowth: resetsGrowth)
            save()
            UserDefaults.standard.set(true, forKey: "tokenGrowthPolicyV2")
        }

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
        confirmedAgentActive = false
        desktopAppActive = false
        publishPetActivity()
        desktopEncounterActivity.reset()
        desktopEncounterSeconds = 0
        agentActivityTask?.cancel(); agentActivityTask = nil
        refreshTask?.cancel(); refreshTask = nil
        tokenScan.cancel()
        let deadline = Date().addingTimeInterval(10)
        while gameCommandInFlight || activitySyncInFlight || accountOperationInFlight || invitationBusy {
            guard Date() < deadline else { throw AppUpdateFailure.localSaveFailed }
            try await Task.sleep(for: .milliseconds(50))
        }
        if isLocalOnly {
            guard !localSaveBlocked, let localSave else { throw AppUpdateFailure.localSaveFailed }
            try localSave.save(game)
            return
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
        guard !isLocalOnly else { return }
        guard let data = persistLocally(), !game.pokemon.isEmpty else { return }
        Task {
            guard !appUpdateBlocked, !preparingAppUpdate, game.activitySyncVersion != 1, syncClient.isSignedIn, !accountOperationInFlight, !gameCommandInFlight, !syncClient.hasPendingGameCommand else { return }
            await syncClient.sync(state: data)
            refreshSyncPresentation()
        }
    }

    private func retryGameSaveSync() async {
        guard !isLocalOnly else { return }
        guard !appUpdateBlocked, !preparingAppUpdate, !game.pokemon.isEmpty, !syncClient.requiresSaveReview else { return }
        if game.activitySyncVersion == 1 { await refreshSharedActivity(); return }
        guard !accountOperationInFlight, !gameCommandInFlight, !syncClient.hasPendingGameCommand, syncClient.isSignedIn, !syncClient.hasPendingConflict,
              let data = try? JSONEncoder().encode(game) else { return }
        await syncClient.sync(state: data)
        refreshSyncPresentation()
    }

    private func refreshSyncPresentation() {
        guard !isLocalOnly else { return }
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
        syncStatus = activityQueueFailure ? L10n.t("활동 전송 큐를 저장하지 못했습니다. 저장 공간과 접근 권한을 확인해 주세요") : syncClient.syncMessage
    }

    @discardableResult
    private func persistLocally() -> Data? {
        guard let data = try? JSONEncoder().encode(sharedAuthoritativeGame ?? game) else { return nil }
        defaults.set(data, forKey: Self.gameKey)
        return data
    }

    private func performGameCommand(_ action: String, item: String? = nil, pokemonID: UUID? = nil, moveSlot: Int? = nil, quantity: Int = 1) {
        if isLocalOnly {
            guard localBattleSteps.isEmpty else {
#if DEBUG
                if Self.battleCommands.contains(action) {
                    Self.localBattleLogger.notice("command=\(action, privacy: .public) result=blockedByDialogue")
                }
#endif
                return
            }
            let before = game
            var steps: [LocalBattleStep] = []
            let result = changeLocal({ $0.performLocalCommand(action, item: item, pokemonID: pokemonID, moveSlot: moveSlot, quantity: quantity, onStep: { steps.append($0) }) },
                                     command: action, steps: { steps })
            // The domain rejects a battle command by leaving the game unchanged; it has no finer error cases.
            if result == .unchanged, before.battle != nil, Self.battleCommands.contains(action) {
                analytics.record(AnalyticsEvent(name: "battle_blocked",
                    properties: ["reason": .string("rejected"), "command": .string(action)]))
            }
            if game != before {
                if let player = game.active, let oldOpponent = before.battle?.wild,
                   (game.battle == nil || game.battle?.wild.id != oldOpponent.id),
                   ["strike", "capture", "useItem"].contains(action), !steps.contains(where: { $0.defeatStage != nil }) {
                    let opponent = steps.last?.opponent ?? oldOpponent
                    let resultPlayer = steps.last?.player ?? player
                    for page in (action == "capture" ? [game.message] : game.message.split(separator: "\n").map(String.init)) where !steps.contains(where: { $0.message == page }) {
                        steps.append(.init(player: resultPlayer, opponent: opponent,
                                           message: String(page), gymID: before.battle?.gym?.gymId))
                    }
                }
                if before.battle != nil, game.battle == nil,
                   !steps.contains(where: { $0.defeatStage != nil }),
                   let player = steps.last?.player ?? before.active, let opponent = steps.last?.opponent ?? before.battle?.wild {
                    if steps.isEmpty {
                        steps.append(.init(player: player, opponent: opponent, message: game.message, gymID: before.battle?.gym?.gymId))
                    }
                    steps.append(.init(player: player, opponent: opponent, message: steps.last?.message ?? game.message,
                                       gymID: before.battle?.gym?.gymId,
                                       opponentCaptured: steps.contains { $0.capture?.result.success == true }, fadesBattleOut: true))
                }
                evolutionBattleContext.removeAll()
                localBattleSteps = steps
                if before.battle != nil, game.battle == nil, let last = steps.last, let battle = before.battle {
                    let captured = game.pokemon.contains { $0.id == battle.wild.id } || game.pendingCapturedPokemon?.id == battle.wild.id
                    displayTracker.expectBattleResult(stepID: last.id, properties: [
                        "battleKind": .string(battle.gym == nil ? "wild" : "gym"),
                        "outcome": .string(AnalyticsTransition.outcome(command: action, steps: steps, capturedWildID: captured)),
                    ])
                }
            }
#if DEBUG
            if before.battle != nil, Self.battleCommands.contains(action) {
                let moves = result == .saved ? steps.compactMap { step in
                    step.move?.moveId.map { "\(step.playerActs ? "player" : "opponent"):\($0)" }
                }.joined(separator: ",") : ""
                Self.localBattleLogger.notice("command=\(action, privacy: .public) result=\(String(describing: result), privacy: .public) switched=\(before.activeID != self.game.activeID) hpBefore=\(before.active?.hp ?? -1) hpAfter=\(self.game.active?.hp ?? -1) moves=\(moves, privacy: .public)")
            }
#endif
            battleFeedback = ["startGym", "strike", "capture", "runAway", "forfeitGym", "switchGym"].contains(action) && !game.message.isEmpty ? game.message : nil
            if action == "startGym" { gymEntranceOpponentID = game.battle?.wild.id }
            if action == "useItem", let item, let value = InventoryItem(rawValue: item) {
                recoveryOptions = .local(item: value, game: game)
                recoveryMessage = game.message
            }
            return
        }
        guard pvpBattle?.isActive != true else { pvpMessage = L10n.t("통신대전이 끝난 뒤 변경할 수 있습니다."); return }
        guard !preparingAppUpdate, !appUpdateBlocked, !accountOperationInFlight, !gameCommandInFlight else { return }
        if battleControlledElsewhere, ["strike", "capture", "useItem", "runAway", "switchGym", "forfeitGym"].contains(action) {
            battleFeedback = L10n.t("다른 기기에서 배틀 중입니다. 이 Mac에서 이어하기를 선택해 주세요")
            return
        }
        connectionIssue = nil
        guard syncClient.isSignedIn else {
            syncStatus = L10n.t("야생 조우와 상점 이용을 위해 GitHub 로그인이 필요합니다")
            connectionIssue = syncStatus
            return
        }
        guard !syncClient.requiresSaveReview, !hasSyncConflict else {
            connectionIssue = L10n.t("기존 모험과 저장본을 먼저 확인해 주세요")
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
                    battleFeedback = L10n.t("다른 기기의 최신 상태를 반영했습니다. 행동을 다시 선택해 주세요")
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
                syncStatus = game.activitySyncVersion == 1 ? L10n.t("서버 요청 대기 중 · 연결을 확인한 뒤 다시 시도해 주세요") : L10n.t("서버 요청을 완료하지 못했습니다. 연결과 저장본을 확인해 주세요")
                battleFeedback = GameSyncClient.commandFeedback(for: error)
                connectionIssue = battleFeedback
                if action == "useItem" {
                    recoveryMessage = L10n.t("도구 사용을 확인하지 못했습니다. 상태가 바뀌었을 수 있으니 사용 가능 여부를 다시 확인해 주세요.")
                }
            }
        }
    }

    private func refreshSharedActivity() async {
        guard !isLocalOnly else { return }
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
            if let state = try await syncClient.pollGameSave(), !gameCommandInFlight {
                try adoptSharedState(state)
            }
            if gameNotifications.permission == .allowed, game.pendingEncounter != nil, !game.encounterNotificationClaimed, !gameCommandInFlight {
                performGameCommand("claimEncounterNotification")
            }
        } catch {
            syncClient.reportActivitySyncFailure()
        }
    }

    private func adoptSharedState(_ state: Data) throws {
        let previousEncounterID = game.pendingEncounter?.pokemon.id
        game = try JSONDecoder().decode(TrainerGame.self, from: state)
        if confirmedEncounterEpoch != game.encounterEpochId {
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
        let owner: UUID
        if isLocalOnly { owner = Self.localOwner }
        else {
            guard let account = syncClient.accountIdentifier, syncClient.isSignedIn else { return }
            owner = account
        }
        let previous = notificationTask
        notificationTask = Task { [weak self] in
            await previous?.value
            guard let self, self.isLocalOnly || (self.syncClient.isSignedIn && self.syncClient.accountIdentifier == owner) else { return }
            await self.gameNotifications.encounter(id: id, accountId: owner)
        }
    }
    private func observeGrowthNotifications(_ state: TrainerGame) {
        if isLocalOnly {
            let previous = notificationTask
            notificationTask = Task { [weak self] in
                await previous?.value
                await self?.gameNotifications.observe(game: state, accountId: Self.localOwner)
            }
            return
        }
        guard let owner = syncClient.accountIdentifier, syncClient.isSignedIn else { return }
        // Preserve state order across suspension without blocking game synchronization.
        let previous = notificationTask
        notificationTask = Task { [weak self] in
            await previous?.value
            guard let self, self.syncClient.accountIdentifier == owner, self.syncClient.isSignedIn else { return }
            await self.gameNotifications.observe(game: state, accountId: owner)
        }
    }
    func consumeNotificationRoute() { notificationRoute = nil }
    func refreshNotificationPermission(request: Bool = false) async {
        await gameNotifications.refreshPermission(requestIfNeeded: request)
        switch gameNotifications.permission {
        case .allowed: notificationStatus = gameNotifications.error ?? L10n.t("알림이 켜져 있습니다")
        case .denied: notificationStatus = L10n.t("알림이 꺼져 있습니다. 시스템 설정에서 허용해 주세요.")
        case .notDetermined: notificationStatus = L10n.t("알림을 허용하면 모험 소식을 받을 수 있어요.")
        }
    }
    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
    }
    func refreshBattleInvitations(force: Bool = false) async {
        guard !isLocalOnly else { return }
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
            if force { invitationMessage = L10n.t("배틀 신청을 불러오지 못했습니다. 다시 시도해 주세요.") }
        }
    }
    func refreshPvpBattle() async {
        guard !isLocalOnly else { return }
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
                pvpMessage = L10n.t("서버 연결을 확인하고 있습니다. 선택은 보존되며 다시 연결하면 복구합니다.")
            }
        }
    }
    func submitPvpAction(_ action: PvpAction) async {
        guard !isLocalOnly else { return }
        guard !appUpdateBlocked, !preparingAppUpdate, !accountOperationInFlight, !pvpBusy,
              let battle = pvpBattle, battle.isActive, let owner = syncClient.accountIdentifier else { return }
        pvpBusy = true
        do {
            let result = try await syncClient.submitPvpAction(action, battleID: battle.id)
            if owner == syncClient.accountIdentifier { pvpBattle = result; pvpMessage = nil }
        } catch {
            if owner == syncClient.accountIdentifier { pvpMessage = L10n.t("선택을 확인하지 못했습니다. 같은 요청으로 다시 확인합니다.") }
        }
        pvpBusy = false
        await refreshPvpBattle()
    }
    func dismissPvpBattle() {
        guard let battle = pvpBattle, !battle.isActive else { return }
        dismissedPvpID = battle.id; pvpBattle = nil
    }
    func sendBattleInvitation(to recipient: UUID) async {
        guard !isLocalOnly else { return }
        guard !appUpdateBlocked, !preparingAppUpdate, !invitationBusy, !accountOperationInFlight, syncClient.isSignedIn,
              let owner = syncClient.accountIdentifier else { return }
        invitationBusy = true; defer { invitationBusy = false }
        let requestID = sendRequests[recipient] ?? UUID(); sendRequests[recipient] = requestID
        do {
            _ = try await syncClient.sendBattleInvitation(to: recipient, requestID: requestID)
            guard syncClient.accountIdentifier == owner else { return }
            sendRequests.removeValue(forKey: recipient); invitationMessage = L10n.t("도전장을 보냈어요! 답장을 기다려 볼까요?")
            await refreshBattleInvitations(force: true)
        } catch {
            if syncClient.accountIdentifier == owner { invitationMessage = L10n.t("신청하지 못했습니다. 상대 ID, 중복 신청 또는 이용 제한을 확인해 주세요. 재시도 시 같은 요청을 사용합니다.") }
        }
    }
    func respondBattleInvitation(_ id: UUID, status: BattleInvitation.Status) async {
        guard !isLocalOnly else { return }
        guard !appUpdateBlocked, !preparingAppUpdate, !invitationBusy, !accountOperationInFlight, syncClient.isSignedIn,
              let owner = syncClient.accountIdentifier else { return }
        invitationBusy = true; defer { invitationBusy = false }
        do {
            _ = try await syncClient.respondBattleInvitation(id, status: status)
            guard syncClient.accountIdentifier == owner else { return }
            invitationMessage = status == .accepted ? L10n.t("대전이 시작되었습니다. 통신대전에서 기술을 선택해 주세요.") : L10n.t("도전장을 정리했어요.")
            await refreshBattleInvitations(force: true)
        } catch {
            if syncClient.accountIdentifier == owner { invitationMessage = L10n.t("이미 처리되었거나 만료된 신청입니다. 목록을 다시 확인해 주세요.") }
            await refreshBattleInvitations(force: true)
        }
    }
    private func openGameNotification(_ route: GameNotificationRoute) async {
        if isLocalOnly {
            guard route.accountId == Self.localOwner, route.kind != .invitation, !preparingAppUpdate else { return }
            notificationRoute = route
            return
        }
        guard !preparingAppUpdate, syncClient.isSignedIn, syncClient.accountIdentifier == route.accountId else { return }
        let openID = UUID(); notificationOpenID = openID
        notificationMessage = L10n.t("최신 모험 소식을 확인하고 있어요.")
        // Never let a delayed request from another account overwrite this account's save.
        do {
            if route.kind == .invitation {
                let inbox = try await syncClient.fetchBattleInvitations()
                guard notificationOpenID == openID, syncClient.accountIdentifier == route.accountId, inbox.userId == route.accountId else { return }
                battleInvitations = inbox.invitations; invitationOwnerID = inbox.userId
            } else {
                guard !gameCommandInFlight, !accountOperationInFlight, !syncClient.hasPendingGameCommand else {
                    notificationMessage = L10n.t("진행 중인 작업이 끝난 뒤 알림을 다시 열어 주세요."); return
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
            notificationMessage = L10n.t("최신 상태를 확인하지 못했습니다. 연결 후 다시 열어 주세요.")
        }
    }
}
