import Foundation
import Testing
@testable import PetDomain

struct LocalGameSaveStoreTests {
    @Test func atomicSaveKeepsPreviousGoodStateAndRecoversCorruption() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalGameSaveStore(url: directory.appendingPathComponent("local.json"))
        #expect(try store.load() == nil)
        var game = TrainerGame()
        try store.save(game)
        game.chooseStarter("Bulbasaur")
        try store.save(game)
        #expect(try store.load()?.snapshot.game == game)
        try Data("broken".utf8).write(to: store.url)
        let loaded = try store.load()
        let recovered = try #require(loaded)
        #expect(recovered.recoveredFromBackup && recovered.snapshot.game.pokemon.isEmpty)
        try store.save(game)
        #expect(try store.load()?.snapshot.game == game)
        #expect(try store.decode(Data(contentsOf: store.backupURL)).game.pokemon.isEmpty)
    }
    @Test func preparingAnActivitySaveLeavesBothFilesUntouchedUntilCommit() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalGameSaveStore(url: directory.appendingPathComponent("game.json"))
        let empty = TrainerGame()
        try store.save(empty)
        var game = empty
        game.chooseLocalStarter("Squirtle", seed: 8, tokenBaseline: 0)
        try store.save(game)
        let previous = game
        game.applyDesktopEncounterActivity(seconds: 10)
        let prepared = try store.prepareSave(game)
        #expect(try store.load()?.snapshot.game == previous)
        #expect(try store.decodeBackup(Data(contentsOf: store.backupURL)).game == empty)
        try prepared.commit()
        #expect(try store.load()?.snapshot.game == game)
        #expect(try store.decodeBackup(Data(contentsOf: store.backupURL)).game == previous)
        try Data("damaged".utf8).write(to: store.url)
        try store.prepareSave(game).commit()
        #expect(try store.decodeBackup(Data(contentsOf: store.backupURL)).game == previous)
        #expect(try store.load()?.snapshot.game == game)
    }

    @Test func unsupportedSchemaDoesNotFallBackOrOverwrite() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalGameSaveStore(url: directory.appendingPathComponent("local.json"))
        try store.save(TrainerGame())
        try store.save(TrainerGame())
        let future = Data("{\"schemaVersion\":3}".utf8)
        try future.write(to: store.url)
        #expect(throws: LocalGameSaveStore.Failure.unsupportedVersion(3)) { try store.load() }
        #expect(throws: LocalGameSaveStore.Failure.unsupportedVersion(3)) { try store.save(TrainerGame()) }
        #expect(try Data(contentsOf: store.url) == future)
    }
    @Test func onlineSaveIsNotSilentlyConverted() throws {
        let store = LocalGameSaveStore(url: URL(fileURLWithPath: "/unused"))
        let local = try JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: TrainerGame()))
        let json = String(decoding: local, as: UTF8.self).replacingOccurrences(of: "\"serverAuthority\":false", with: "\"serverAuthority\":true")
        let data = Data(json.utf8)
        #expect(throws: LocalGameSaveStore.Failure.onlineSave) { try store.decode(data) }
    }

    @Test func explicitRestorePreservesUnrecognizedOriginal() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalGameSaveStore(url: directory.appendingPathComponent("game.json"))
        try store.save(TrainerGame())
        let original = Data("{\"schemaVersion\":99}".utf8)
        try original.write(to: store.url)
        var restored = TrainerGame()
        restored.chooseLocalStarter("Squirtle", seed: 1)
        try store.restore(restored)
        #expect(try store.load()?.snapshot.game == restored)
        let archive = try #require(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first { $0.lastPathComponent.contains("before-restore") })
        #expect(try Data(contentsOf: archive) == original)
    }
}
