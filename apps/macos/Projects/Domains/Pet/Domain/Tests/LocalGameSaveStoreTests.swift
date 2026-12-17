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
        let future = Data("{\"schemaVersion\":4}".utf8)
        try future.write(to: store.url)
        #expect(throws: LocalGameSaveStore.Failure.unsupportedVersion(4)) { try store.load() }
        #expect(throws: LocalGameSaveStore.Failure.unsupportedVersion(4)) { try store.save(TrainerGame()) }
        #expect(try Data(contentsOf: store.url) == future)
    }
    /// Apps before the Johto species refuse version 3 and keep the file; a save they can read stays version 2.
    @Test func onlySavesWithJohtoDataUseVersionThree() throws {
        func local(_ species: String, level: Int = 10) -> GamePokemon {
            var pet = GamePokemon(species: species, level: level)
            var random = LocalBattleRandom(state: 5)
            pet.refreshLocalStats(random: &random)
            return pet
        }
        func version(_ game: TrainerGame) -> Int { LocalGameSaveStore.Snapshot(game: game).schemaVersion }
        var kanto = TrainerGame()
        #expect(version(kanto) == 2)
        kanto.chooseLocalStarter("Squirtle", seed: 1)
        #expect(version(kanto) == 2)

        let chikorita = local("Chikorita")
        var places: [String: TrainerGame] = [:]
        places["party"] = { var game = kanto; game.pokemon.append(chikorita); return game }()
        places["box"] = { var game = kanto; game.storage.place(chikorita, box: 0, slot: 0, now: Date()); return game }()
        places["pending capture"] = { var game = kanto; game.pendingCapturedPokemon = chikorita; return game }()
        places["pending encounter"] = { var game = kanto; game.pendingEncounter = WildEncounter(pokemon: chikorita, createdAt: Date()); return game }()
        places["trainer's next Pokémon"] = {
            var game = kanto
            var encounter = WildEncounter(pokemon: local("Rattata"), createdAt: Date())
            encounter.trainer = .init(classID: "youngster", remainingOpponents: [chikorita])
            game.pendingEncounter = encounter
            return game
        }()
        places["wild battle"] = { var game = kanto; game.battle = BattleState(wild: chikorita, log: ""); return game }()
        places["unsettled trade"] = { var game = kanto; game.unsettledTrade = TradeRecord(id: UUID(), peer: UUID(), given: chikorita, receivedID: kanto.pokemon[0].id); return game }()
        places["caught"] = { var game = kanto; game.caughtSpecies = [152]; return game }()
        places["recent wild"] = { var game = kanto; game.recentWildSpecies = [152]; return game }()
        places["new move"] = {
            var game = kanto
            var pikachu = local("Pikachu", level: 25)
            pikachu.moves[0] = LocalMoveCatalog.data.moves.first { $0.moveId == 204 }!
            game.pokemon.append(pikachu)
            return game
        }()
        for (place, game) in places { #expect(version(game) == 3, "\(place)") }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalGameSaveStore(url: directory.appendingPathComponent("game.json"))
        let johto = try #require(places["party"])
        try store.save(johto)
        let loaded = try #require(try store.load()).snapshot
        #expect(loaded.schemaVersion == 3 && loaded.game == johto)
        #expect(try store.decode(store.encode(loaded.game)).schemaVersion == 3)
        try store.save(kanto)
        #expect(try store.load()?.snapshot.schemaVersion == 2)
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
