import Foundation
import PetDomain
import PetPresentation
import TokenUsageTracking
import UserNotifications

@MainActor
final class TokenUsageStore: TokenUsageViewState {
    @Published private(set) var game: TrainerGame
    private let reader = LocalTokenUsageReader()
    private let defaults: UserDefaults
    private var refreshTask: Task<Void, Never>?
    private static let gameKey = "trainer-game"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        game = defaults.data(forKey: Self.gameKey).flatMap { try? JSONDecoder().decode(TrainerGame.self, from: $0) } ?? TrainerGame()
    }

    func start() {
        guard refreshTask == nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        refresh()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
    }

    func chooseStarter(_ species: String) { game.chooseStarter(species); save(); refresh() }
    func chooseActive(_ id: UUID) { game.chooseActive(id); save() }
    func startBattle() { game.startBattle(); save() }
    func runAway() {
        game.runAway()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["wild-encounter"])
        save()
    }
    func useMove(at slot: Int) { game.useMove(at: slot); save() }
    func resolveVictory(capture: Bool) { game.resolveVictory(capture: capture); save() }
    func purchase(_ item: InventoryItem) { _ = game.purchase(item); save() }
    func useItem(_ item: InventoryItem, moveSlot: Int?) { _ = game.useItem(item, moveSlot: moveSlot); save() }
    func throwBall(_ ball: InventoryItem) { _ = game.throwBall(ball); save() }
    func usePotion() { game.usePotion(); save() }
    func useEther() { game.useEther(); save() }
    func freeRest() { game.freeRest(); save() }
    func acceptPendingEvolution() { game.acceptEvolution(); save() }
    func cancelPendingEvolution() { game.cancelEvolution(); save() }

    private func refresh() {
        let reader = reader
        Task.detached { [weak self] in
            let total = reader.readSnapshot().totalTokens
            await self?.apply(total: total)
        }
    }

    private func apply(total: Int) {
        let appeared = game.applyTokens(total)
        save()
        guard appeared, let name = game.pendingEncounter?.pokemon.name else { return }
        let content = UNMutableNotificationContent()
        content.title = "Wild Pokémon appeared!"
        content.body = "\(name) is waiting. Open pokeAIlday to battle."
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "wild-encounter", content: content, trigger: nil))
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(game) else { return }
        defaults.set(data, forKey: Self.gameKey)
    }
}
