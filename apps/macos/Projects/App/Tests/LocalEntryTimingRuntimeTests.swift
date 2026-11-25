import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

@MainActor
struct LocalEntryTimingRuntimeTests {
    @Test func entryDialogueBlocksMovesAndPersistsOnceAcrossReopen() throws {
        let suite = "entry-timing-\(UUID())", folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
        var player = try #require(game.active)
        player.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: 1, slot: 1, abilityId: 22,
            identifier: "intimidate", displayName: "위협", supported: true)
        player.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        func makeStore() -> TokenUsageStore {
            TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: EntryTimingNotificationTransport(),
                reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        }
        let store = makeStore()
        store.startGym(.boulder)
        #expect(store.localBattleSteps.count == 1 && store.localBattleSteps.first?.startsBattle == true)
        #expect(store.game.battle?.opponentStages?["attack"] == -1)
        let before = store.game
        store.useMove(at: 0)
        #expect(store.game == before)
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == before)
        store.advanceLocalBattleDialogue()
        #expect(store.localBattleSteps.isEmpty)
        let reopened = makeStore()
        #expect(reopened.localBattleSteps.isEmpty)
        #expect(reopened.game.battle?.opponentStages?["attack"] == -1)
        reopened.useMove(at: 0)
        #expect(!reopened.localBattleSteps.contains { $0.message.contains("위협") })

        // Old saves without entry flags reconcile before exposing a move menu.
        var oldBattle = try #require(before.battle)
        oldBattle.playerConditions = nil; oldBattle.opponentConditions = nil; oldBattle.opponentStages = nil
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(oldBattle))
        let old = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        try LocalGameSaveStore(url: url).save(old)
        let resumed = makeStore()
        #expect(resumed.localBattleSteps.count == 1 && resumed.localBattleSteps.first?.startsBattle == false)
        #expect(resumed.game.active?.moves[0].pp == 40)
        #expect(resumed.game.battle?.opponentStages?["attack"] == -1)
        #expect(makeStore().localBattleSteps.isEmpty)
    }
    @Test func entryWithoutAbilityDialogueReachesCommandPromptWithoutStaleIntroFeedback() async throws {
        let suite = "wild-entry-prompt-\(UUID())", folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        let foe = GamePokemon(species: "Rattata", level: 5)
        json["pendingEncounter"] = ["pokemon": try JSONSerialization.jsonObject(with: JSONEncoder().encode(foe)), "createdAt": 0]
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: EntryTimingNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        #expect(store.game.battle == nil && store.game.pendingEncounter != nil)
        let moves = store.game.active?.moves
        let prepare = store.prepareLocalSave
        store.prepareLocalSave = { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        await store.startBattle()
        #expect(store.game.battle == nil && store.game.pendingEncounter?.pokemon.id == foe.id)
        #expect(store.localBattleSteps.isEmpty && !store.gameCommandInFlight)
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == store.game)
        store.prepareLocalSave = prepare
        await store.startBattle()
        #expect(store.game.battle != nil && store.game.pendingEncounter == nil)
        #expect(store.localBattleSteps.isEmpty && store.battleFeedback == nil)
        #expect(store.game.active?.moves == moves && store.game.battle?.wild.moves == foe.moves)
        let committed = store.game
        await store.startBattle()
        #expect(store.game == committed && store.localBattleSteps.isEmpty && store.battleFeedback == nil)
    }

}

@MainActor
private final class EntryTimingNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
