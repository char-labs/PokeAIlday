import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

@MainActor
struct LocalGymPrizeRuntimeTests {
    @Test func machineLearningRollsBackOnSaveFailure() throws {
        let suite = "machine-learning-runtime-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 1)
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        fields["inventory"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Inventory(stacks: [.tm03: 1])))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: fields))
        try LocalGameSaveStore(url: url).save(game)
        let reader = LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex"))
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url,
            notificationTransport: GymPrizeNotificationTransport(), reader: reader)
        let before = store.game
        let pet = try #require(before.active)
        try FileManager.default.removeItem(at: folder)
        try Data("not-a-directory".utf8).write(to: folder)
        let failed = store.teachMachine(.tm03, pokemonID: pet.id, replacing: pet.moves.count)
        #expect(!failed && store.game == before)
        try FileManager.default.removeItem(at: folder)
        store.retryLocalSave()
        let learned = store.teachMachine(.tm03, pokemonID: pet.id, replacing: pet.moves.count)
        #expect(learned)
        let restored = try #require(try LocalGameSaveStore(url: url).load()?.snapshot.game)
        #expect(restored.active?.moves.last?.moveId == 352)
        #expect(restored.inventory.quantity(of: .tm03) == 0)
    }

    @Test func prizeAndBadgeCommitTogetherAndDialogueCannotPayAgain() throws {
        for failFirstSave in [false, true] {
            let suite = "gym-prize-runtime-\(UUID())"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
            defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
            let url = folder.appendingPathComponent("game.json")
            try LocalGameSaveStore(url: url).save(try finalBrockBattle())
            let reader = LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex"))
            let store = TokenUsageStore(defaults: defaults, localSaveURL: url,
                notificationTransport: GymPrizeNotificationTransport(), reader: reader)
            let before = store.game
            if failFirstSave {
                try FileManager.default.removeItem(at: folder)
                try Data("not-a-directory".utf8).write(to: folder)
                store.useMove(at: 0)
                #expect(store.game == before && store.localBattleSteps.isEmpty)
                #expect(store.connectionIssue != nil)
                try FileManager.default.removeItem(at: folder)
                store.retryLocalSave()
                #expect(store.game == before)
            }
            store.useMove(at: 0)
            let committed = store.game
            #expect(committed.money == 6680 && committed.gymBadgeTier == 1 && committed.battle == nil)
            #expect(committed.inventory.quantity(of: .tm80) == 1)
            #expect(store.localBattleSteps.filter(\.fadesBattleOut).count == 1 && store.localBattleSteps.last?.fadesBattleOut == true)
            let pages = store.localBattleSteps.filter { !$0.fadesBattleOut }.map(\.message)
            #expect(Array(pages.suffix(5)) == ["웅에게 승리했다!", GymBadge.boulder.victoryDialogue,
                "상금으로 1680원을 손에 넣었다!", "그레이배지를 받았다!", "TM80 스톤샤워를 받았다!"])
            #expect(pages.filter { $0 == "상금으로 1680원을 손에 넣었다!" }.count == 1)
            store.useMove(at: 0)
            #expect(store.game == committed)
            for _ in 0..<500 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
            #expect(store.game == committed)
            store.useMove(at: 0)
            #expect(store.game.money == committed.money && store.game.gymBadgeTier == 1)
            let restarted = TokenUsageStore(defaults: defaults, localSaveURL: url,
                notificationTransport: GymPrizeNotificationTransport(), reader: reader)
            #expect(restarted.game.money == committed.money && restarted.game.gymBadgeTier == 1)
            #expect(restarted.localBattleSteps.isEmpty)
            #expect(restarted.game.inventory.quantity(of: .tm80) == 1)
            #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game.money == committed.money)
        }
    }

    private func finalBrockBattle() throws -> TrainerGame {
        var game = TrainerGame(); game.chooseLocalStarter("Squirtle", seed: 1)
        var player = GamePokemon(species: "Squirtle", level: 100)
        player.moves = [.init(name: "Swift", power: 10000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        var foe = GamePokemon(species: "Onix", level: 14)
        foe.hp = 1
        foe.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = 1; battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
        battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [], opponentCount: 2)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
        json["activeID"] = player.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
}

@MainActor
private final class GymPrizeNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
