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
            try LocalGameSaveStore(url: url).save(try finalGymBattle())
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
            #expect(store.localBattleSteps.last?.trainerAppearance == .standing)
            #expect(store.localBattleSteps.filter { $0.trainerAppearance == .entering }.map(\.message) == [GymBadge.boulder.victoryDialogue])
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

    @Test func finalGymVictoryEndsWithTheMasterBallGift() throws {
        let suite = "master-ball-gift-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(try finalGymBattle(badge: .earth))
        let reader = LocalTokenUsageReader(claudeRoot: folder, codexRoot: folder)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url,
            notificationTransport: GymPrizeNotificationTransport(), reader: reader)
        store.useMove(at: 0)
        let pages = store.localBattleSteps.filter { !$0.fadesBattleOut }.map(\.message)
        #expect(Array(pages.suffix(4)) == ["비주기: 여덟 배지를 모두 모았군. 이 마스터볼을 받아라.", "마스터볼을 얻었다!",
                                           "관장들이 한층 강해진 포켓몬으로 재대결을 기다린다는 소문이 들린다…",
                                           "어딘가에 무시무시하게 강한 트레이너가 나타났다는 소문이 들린다…"])
        let saved = try #require(try LocalGameSaveStore(url: url).load()?.snapshot.game)
        #expect(saved.gymBadgeTier == 8 && saved.inventory.quantity(of: .masterBall) == 1)
    }

    @Test func specialTrainerStartQueuesEntranceOnlyForTheNewBattle() throws {
        for trainer in SpecialTrainer.allCases {
            let suite = "special-trainer-runtime-\(UUID())"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
            defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
            let url = folder.appendingPathComponent("game.json")
            var game = TrainerGame()
            game.chooseLocalStarter("Squirtle", seed: 3)
            var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
            fields["earnedGymBadges"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
                GymBadge.allCases.map { EarnedGymBadge(badge: $0, earnedAt: .distantPast) }))
            // Red appears only after Green has been beaten.
            if trainer == .red { fields["defeatedSpecialTrainers"] = [SpecialTrainer.green.rawValue] }
            let save = LocalGameSaveStore(url: url)
            try save.save(JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: fields)))
            let reader = LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex"))
            let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: GymPrizeNotificationTransport(), reader: reader)
            store.performGameCommand(.startTrainerBattle(trainer))
            let battle = try #require(store.game.battle)
            let opening = store.localBattleSteps.prefix { $0.trainerAppearance == .fieldDialogue }
            #expect(opening.first?.message == (trainer == .green ? "그린: 여어 왔구나" : "...... ...... ......\n...... ...... ......"))
            #expect(opening.count == (trainer == .green ? 8 : 1))
            for _ in opening { store.advanceLocalBattleDialogue() }
            if trainer == .red { #expect(store.localBattleSteps.first?.startsBattle == true) }
            #expect(store.gymEntranceOpponentID == battle.wild.id)
            #expect(store.localBattleSteps.filter { $0.weather?.phase == .overworldStart }.count == (trainer == .red ? 1 : 0))
            let resumed = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: GymPrizeNotificationTransport(), reader: reader)
            #expect(resumed.game.battle == battle)
            #expect(resumed.gymEntranceOpponentID == nil)
        }
    }

    private func finalGymBattle(badge: GymBadge = .boulder) throws -> TrainerGame {
        var game = TrainerGame(); game.chooseLocalStarter("Squirtle", seed: 1)
        var player = GamePokemon(species: "Squirtle", level: 100)
        player.moves = [.init(name: "Swift", power: 10000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        var foe = GamePokemon(species: "Onix", level: 14)
        foe.hp = 1
        foe.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = 1; battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
        battle.gym = GymChallenge(gymId: badge.rawValue, remainingOpponents: [], opponentCount: 2)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
        let priorBadges = GymBadge.allCases.prefix { $0 != badge }.map { EarnedGymBadge(badge: $0, earnedAt: Date()) }
        json["earnedGymBadges"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(priorBadges))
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
