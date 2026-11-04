import Foundation
import PetDomain
import PetPresentation
import TokenUsageTracking
import UserNotifications

@MainActor
final class TokenUsageStore: TokenUsageViewState {
    @Published private(set) var game: TrainerGame
    @Published private(set) var isSignedIn: Bool
    @Published private(set) var hasSyncConflict: Bool
    @Published private(set) var syncStatus: String?
    @Published private(set) var deviceSessions: [DeviceSessionSummary] = []
    @Published private(set) var rosterMaximumPokemonCount = TrainerGame.maximumPokemonCount
    @Published private(set) var isAgentActive = false
    @Published private(set) var accountOperationInFlight = false
    @Published private(set) var accountMessage: String?

    func endAccountSession(deletingAccount: Bool) async {
        guard !accountOperationInFlight, !gameCommandInFlight else { return }
        accountOperationInFlight = true
        defer { accountOperationInFlight = false }
        do {
            try await syncClient.endAccountSession(deletingAccount: deletingAccount)
            if deletingAccount {
                game = TrainerGame()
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
    @Published private(set) var battlePresentation: BattlePresentation?
    @Published private(set) var battleFeedback: String?
    private var battlePresentationGate = BattlePlaybackGate()
    private var nextLearningRefresh = Date.distantPast
    func refreshLearnedMoves() { performGameCommand("refreshLearning") }
    func chooseLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {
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
    private let defaults: UserDefaults
    private let syncClient = GameSyncClient.shared
    private var refreshTask: Task<Void, Never>?
    private var activityWindow = AgentActivityWindow()
    private var hasEstablishedTokenBaseline = false
    private var refreshCount = 0
    private static let gameKey = "trainer-game"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        game = defaults.data(forKey: Self.gameKey).flatMap { try? JSONDecoder().decode(TrainerGame.self, from: $0) } ?? TrainerGame()
        isSignedIn = syncClient.isSignedIn
        hasSyncConflict = syncClient.hasPendingConflict
        syncStatus = syncClient.syncMessage
    }

    func start() {
        guard refreshTask == nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        refresh()
        Task { await refreshGamePolicy() }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                self?.refresh()
                self?.refreshCount += 1
                if self?.refreshCount.isMultiple(of: 15) == true {
                    await self?.retryGameSaveSync()
                }
            }
        }
    }

    func chooseStarter(_ species: String) { game.chooseStarter(species); save(); refresh() }
    func chooseActive(_ id: UUID) { game.chooseActive(id); save() }
    func startBattle() { performGameCommand("startBattle") }
    func runAway() {
        performGameCommand("runAway")
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["wild-encounter"])
        save()
    }
    func useMove(at slot: Int) { performGameCommand("strike", item: String(slot)) }
    func resolveVictory(capture: Bool) { game.resolveVictory(capture: capture); save() }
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
        game.acceptEvolution()
        save()
        if game.serverAuthority { performGameCommand("refreshLearning") }
    }
    func cancelPendingEvolution() { game.cancelEvolution(); save() }

    func resolveSyncConflict(useServer: Bool) {
        if let data = syncClient.resolveConflict(useServer: useServer),
           let remoteGame = try? JSONDecoder().decode(TrainerGame.self, from: data) {
            game = remoteGame
            persistLocally()
            if let canonical = try? JSONEncoder().encode(remoteGame) {
                syncClient.markSynced(state: canonical)
            }
        }
        if !useServer { save() }
        refreshSyncPresentation()
    }

    func resolveRosterRelease(releasing id: UUID) {
        if game.serverAuthority { performGameCommand("release", pokemonID: id); return }
        game.resolveRosterRelease(releasing: id, maximumPokemonCount: rosterMaximumPokemonCount)
        save()
    }

    func signInAndSync() async {
        do {
            await refreshGamePolicy()
            let localData = try JSONEncoder().encode(game)
            if let serverData = try await syncClient.signIn(localState: localData) {
                if let serverGame = try? JSONDecoder().decode(TrainerGame.self, from: serverData) {
                    game = serverGame
                    persistLocally()
                }
            } else if !syncClient.hasPendingConflict {
                let local = try JSONEncoder().encode(game)
                await syncClient.sync(state: local)
            }
            refreshSyncPresentation()
        } catch {
            syncClient.reportSignInFailure()
            refreshSyncPresentation()
        }
    }

    private func refreshGamePolicy() async {
        if let catalog = try? await syncClient.fetchWildCatalog() {
            encounterPolicy = (catalog.rules.encounterXP, TimeInterval(catalog.rules.cooldownSeconds))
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
            try await syncClient.revokeDeviceSession(id)
            deviceSessions.removeAll { $0.id == id }
        } catch {
            syncClient.reportDeviceSessionFailure()
        }
        refreshSyncPresentation()
    }

    private func refresh() {
        let reader = reader
        Task.detached { [weak self] in
            let observation = reader.readObservation()
            await self?.apply(observation: observation)
        }
    }

    private func apply(observation: TokenUsageObservation) {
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
        isAgentActive = activityWindow.isActive()

        let previousGame = game
        let appeared = game.applyTokens(observation.snapshot.totalTokens, createsLocalEncounter: false)
        if game.serverAuthority, isSignedIn, !hasSyncConflict, game.battle == nil,
           game.pokemon.contains(where: \.needsLearningRefresh), Date() >= nextLearningRefresh {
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
        guard appeared, let name = game.pendingEncounter?.pokemon.name else { return }
        let content = UNMutableNotificationContent()
        content.title = "Wild Pokémon appeared!"
        content.body = "\(name) is waiting. Open pokeAIlday to battle."
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "wild-encounter", content: content, trigger: nil))
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(game) else { return }
        defaults.set(data, forKey: Self.gameKey)
        Task {
            guard syncClient.isSignedIn, !accountOperationInFlight, !gameCommandInFlight, !syncClient.hasPendingGameCommand else { return }
            await syncClient.sync(state: data)
            refreshSyncPresentation()
        }
    }

    private func retryGameSaveSync() async {
        guard !accountOperationInFlight, !gameCommandInFlight, !syncClient.hasPendingGameCommand, syncClient.isSignedIn, !syncClient.hasPendingConflict,
              let data = try? JSONEncoder().encode(game) else { return }
        await syncClient.sync(state: data)
        refreshSyncPresentation()
    }

    private func refreshSyncPresentation() {
        isSignedIn = syncClient.isSignedIn
        hasSyncConflict = syncClient.hasPendingConflict
        syncStatus = syncClient.syncMessage
    }

    private func persistLocally() {
        guard let data = try? JSONEncoder().encode(game) else { return }
        defaults.set(data, forKey: Self.gameKey)
    }

    private func performGameCommand(_ action: String, item: String? = nil, pokemonID: UUID? = nil, moveSlot: Int? = nil) {
        guard !accountOperationInFlight, !gameCommandInFlight else { return }
        guard syncClient.isSignedIn else { syncStatus = "야생 조우와 상점 이용을 위해 GitHub 로그인이 필요합니다"; return }
        gameCommandInFlight = true
        battleFeedback = nil
        Task {
            defer { gameCommandInFlight = false }
            do {
                try await syncClient.prepareGameCommand(state: JSONEncoder().encode(game))
                let data = try await syncClient.gameCommand(id: UUID(), action: action, item: item, pokemonID: pokemonID, moveSlot: moveSlot)
                game = try JSONDecoder().decode(TrainerGame.self, from: data)
                persistLocally()
                syncClient.markSynced(state: try JSONEncoder().encode(game))
                if let presentation = syncClient.latestBattlePresentation, battlePresentationGate.claim(presentation.id) {
                    battlePresentation = presentation
                }
                refreshSyncPresentation()
                if action == "useItem", let item, let inventoryItem = InventoryItem(rawValue: item) {
                    recoveryMessage = game.message
                    await loadRecoveryOptions(for: inventoryItem)
                    recoveryMessage = game.message
                }
            } catch {
                refreshSyncPresentation()
                syncStatus = "서버 요청을 완료하지 못했습니다. 연결과 저장본을 확인해 주세요"
                battleFeedback = GameSyncClient.commandFeedback(for: error)
                if action == "useItem" {
                    recoveryMessage = "도구 사용을 확인하지 못했습니다. 상태가 바뀌었을 수 있으니 사용 가능 여부를 다시 확인해 주세요."
                }
            }
        }
    }
}
