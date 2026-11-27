import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

@MainActor
struct LocalCaptureRuntimeTests {
    private let previousTurn = "Previous turn summary"

    private func fixture(success: Bool) throws -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        var foe = GamePokemon(species: "Rattata", level: 5)
        foe.moves = [.init(name: "Quick Attack", power: 40, pp: 30, maxPP: 30, moveId: 98, type: "normal", damageClass: "physical")]
        if success { foe.hp = 1; foe.status = .sleep }
        var battle = BattleState(wild: foe, log: previousTurn)
        for seed in 1...1000 {
            let result = CapturePolicy.resolve(currentHP: foe.hp, maxHP: foe.maxHP, baseCatchRate: foe.baseCatchRate, ball: .pokeBall, status: foe.status, seed: "\(seed):1:pokeBall")
            if result.success == success { battle.localRandomState = UInt64(seed); break }
        }
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func capturePublishesOneReceiptAndDoesNotRepeatOnDialogueInput() throws {
        for success in [true, false] {
            let suite = "capture-runtime-\(UUID())"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
            defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
            let url = folder.appendingPathComponent("game.json")
            try LocalGameSaveStore(url: url).save(fixture(success: success))
            let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: CaptureTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
            let balls = store.game.inventory.quantity(of: .pokeBall)
            store.throwBall(.pokeBall)
            let receipt = try #require(store.localBattleSteps.first?.capture)
            #expect(receipt.result.success == success)
            #expect(store.localBattleSteps.filter(\.fadesBattleOut).count == (success ? 1 : 0))
            if success { #expect(store.localBattleSteps.last?.opponentCaptured == true) }
            #expect(receipt.initialPartyCount == 1)
            let awards = store.localBattleSteps.compactMap(\.experienceAward).filter { $0.rawExperience > 0 }
            #expect(awards.count == (success ? 1 : 0))
            let committed = store.game
            #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == committed)
            store.throwBall(.pokeBall)
            #expect(store.game == committed)
            #expect(store.localBattleSteps.filter { $0.capture != nil }.count == 1)
            #expect(store.localBattleSteps.filter { $0.message == CaptureDialogue.result(receipt.result, pokemon: "Rattata") && !$0.fadesBattleOut }.count == 1)
            #expect(!store.localBattleSteps.contains { $0.message == previousTurn })
            #expect(store.localBattleSteps.filter { $0.move?.moveId == 98 && !$0.playerActs }.count == (success ? 0 : 1))
            if !success { #expect(committed.battle?.wild.moves.first?.pp == 29) }
            for _ in 0..<500 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
            #expect(store.game == committed)
            #expect(store.game.inventory.quantity(of: .pokeBall) == balls - 1)
            #expect((store.game.battle == nil) == success)
            #expect(store.battleFeedback == nil)
        }
    }

    @Test func failedSaveDoesNotPublishCaptureOrConsumeBall() throws {
        let suite = "capture-save-failure-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(fixture(success: true))
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: CaptureTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        let before = store.game
        try FileManager.default.removeItem(at: folder)
        try Data("blocked parent".utf8).write(to: folder)
        store.throwBall(.pokeBall)
        #expect(store.game == before)
        #expect(store.localBattleSteps.isEmpty)
        #expect(store.connectionIssue != nil)
    }
}

@MainActor
private final class CaptureTestNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
