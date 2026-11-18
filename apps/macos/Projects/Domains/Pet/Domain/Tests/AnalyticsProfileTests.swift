import Foundation
import Testing
@testable import PetDomain

struct AnalyticsProfileTests {
    @Test func freshGameReceivesNewAdventureProfileOnce() throws {
        var game = TrainerGame()
        let first = UUID()

        let assigned = game.assignAnalyticsProfileIfNeeded(id: first)
        let reassigned = game.assignAnalyticsProfileIfNeeded(id: UUID())

        #expect(assigned)
        #expect(!reassigned)
        #expect(game.analyticsProfile == AnalyticsProfile(id: first, origin: .newAdventure))
    }

    @Test func saveCreatedBeforeAnalyticsIsMarkedExisting() throws {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        let id = UUID()

        game.assignAnalyticsProfileIfNeeded(id: id)

        #expect(game.analyticsProfile == AnalyticsProfile(id: id, origin: .existingSave))
    }

    @Test func schemaOneSaveWithoutProfileStillLoadsAndProfileSurvivesSaveAndBackup() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalGameSaveStore(url: directory.appendingPathComponent("local.json"))
        var game = TrainerGame()
        game.chooseLocalStarter("Charmander", seed: 2)
        let legacy = try JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: game))
        #expect(!String(decoding: legacy, as: UTF8.self).contains("analyticsProfile"))
        #expect(try store.decode(legacy).game.analyticsProfile == nil)

        game.assignAnalyticsProfileIfNeeded(id: UUID())
        try store.save(game)
        try store.save(game)
        try Data("broken".utf8).write(to: store.url)

        let recovered = try #require(try store.load())
        #expect(recovered.recoveredFromBackup)
        #expect(recovered.snapshot.game.analyticsProfile == game.analyticsProfile)
    }

    @Test func restoredBackupKeepsItsProfile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalGameSaveStore(url: directory.appendingPathComponent("local.json"))
        var exported = TrainerGame()
        exported.assignAnalyticsProfileIfNeeded(id: UUID())
        exported.chooseLocalStarter("Squirtle", seed: 3)
        let data = try JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: exported))

        try store.restore(try store.decode(data).game)

        #expect(try store.load()?.snapshot.game.analyticsProfile == exported.analyticsProfile)
    }

    @Test func newEncountersCarryAnAnalyticsIdAndLegacyEncountersDecode() throws {
        var base = TrainerGame()
        base.chooseLocalStarter("Bulbasaur", seed: 1)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["encounterXP"] = TrainerGame.localEncounterCredits
        var game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))

        let created = game.createLocalEncounter(now: Date(timeIntervalSince1970: 1_000_000), seed: 1)
        #expect(created)

        let encounter = try #require(game.pendingEncounter)
        #expect(encounter.analyticsID != nil)
        let legacy = try JSONEncoder().encode(WildEncounter(pokemon: encounter.pokemon, createdAt: encounter.createdAt, analyticsID: nil))
        #expect(!String(decoding: legacy, as: UTF8.self).contains("analyticsID"))
        #expect(try JSONDecoder().decode(WildEncounter.self, from: legacy).analyticsID == nil)
    }
}
