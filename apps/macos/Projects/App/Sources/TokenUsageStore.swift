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
    func startBattle() { game.startBattle(maximumPokemonCount: rosterMaximumPokemonCount); save() }
    func runAway() {
        game.runAway()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["wild-encounter"])
        save()
    }
    func useMove(at slot: Int) { game.useMove(at: slot); save() }
    func resolveVictory(capture: Bool) { game.resolveVictory(capture: capture); save() }
    func purchase(_ item: InventoryItem) { _ = game.purchase(item); save() }
    func useItem(_ item: InventoryItem, moveSlot: Int?) { _ = game.useItem(item, moveSlot: moveSlot); save() }
    func throwBall(_ ball: InventoryItem) { _ = game.throwBall(ball, maximumPokemonCount: rosterMaximumPokemonCount); save() }
    func usePotion() { game.usePotion(); save() }
    func useEther() { game.useEther(); save() }
    func freeRest() { game.freeRest(); save() }
    func acceptPendingEvolution() { game.acceptEvolution(); save() }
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
        if hasEstablishedTokenBaseline {
            activityWindow.record(newlyObservedTokens: observation.newlyObservedTokens)
        } else {
            hasEstablishedTokenBaseline = true
        }
        isAgentActive = activityWindow.isActive()

        let previousGame = game
        let appeared = game.applyTokens(observation.snapshot.totalTokens)
        if game != previousGame { save() }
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
            await syncClient.sync(state: data)
            refreshSyncPresentation()
        }
    }

    private func retryGameSaveSync() async {
        guard syncClient.isSignedIn, !syncClient.hasPendingConflict,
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
}
