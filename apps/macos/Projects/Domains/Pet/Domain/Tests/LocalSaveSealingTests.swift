import Foundation
import Testing
@testable import PetDomain

struct LocalSaveSealingTests {
    private let releaseLike = LocalSaveCipher(keyID: 7, keyBytes: Array(repeating: 0x42, count: 32))

    private func temporaryStore(allowsLegacyPlaintext: Bool = true) -> (LocalGameSaveStore, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = LocalGameSaveStore(url: directory.appendingPathComponent("game.json"), cipher: releaseLike,
                                       allowsLegacyPlaintext: allowsLegacyPlaintext)
        return (store, directory)
    }

    private func starterGame() -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        return game
    }

    /// Edits the plaintext snapshot JSON, as a tool with the key could, and seals it again.
    private func sealedEdit(_ game: TrainerGame, _ edit: (inout [String: Any]) -> Void) throws -> Data {
        let plaintext = try JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: game))
        var root = try #require(JSONSerialization.jsonObject(with: plaintext) as? [String: Any])
        var gameObject = try #require(root["game"] as? [String: Any])
        edit(&gameObject)
        root["game"] = gameObject
        return try releaseLike.seal(JSONSerialization.data(withJSONObject: root))
    }

    private func flippingByte(at index: Int, in data: Data) -> Data {
        var bytes = [UInt8](data)
        bytes[index] ^= 0x01
        return Data(bytes)
    }

    @Test func pickerChecksFileSizeAndEnvelopeBeforeImport() throws {
        let (store, directory) = temporaryStore()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("backup")
        let game = starterGame()
        try store.encode(game).write(to: file)
        #expect(try store.decodeBackup(at: file).game == game)
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(LocalGameSaveStore.maximumBackupBytes + 1))
        try handle.close()
        #expect(throws: LocalSaveCipher.Failure.malformed) { try store.decodeBackup(at: file) }
        try Data(repeating: 0, count: 128).write(to: file)
        #expect(throws: LocalSaveCipher.Failure.malformed) { try store.decodeBackup(at: file) }
    }

    @Test func sealedSaveRoundTripsWithoutReadableGameFields() throws {
        let (store, directory) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let game = starterGame()

        try store.save(game)
        let first = try Data(contentsOf: store.url)
        try store.save(game)
        let second = try Data(contentsOf: store.url)

        #expect(try store.load()?.snapshot.game == game)
        let backup = try Data(contentsOf: store.backupURL)
        #expect(LocalSaveCipher.isEnvelope(first) && LocalSaveCipher.isEnvelope(backup))
        #expect(first != second)
        for field in ["inventory", "pokemon", "money", "Bulbasaur"] {
            #expect(first.range(of: Data(field.utf8)) == nil)
        }
    }

    @Test func tamperedPrimaryRecoversBackupAndTamperedPairIsPreserved() throws {
        let (store, directory) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let older = starterGame()
        var newer = older
        let bought = newer.purchase(.potion)
        #expect(bought)
        try store.save(older)
        try store.save(newer)
        let sealed = try Data(contentsOf: store.url)

        try flippingByte(at: sealed.count - 20, in: sealed).write(to: store.url)
        let recovered = try #require(try store.load())
        #expect(recovered.recoveredFromBackup && recovered.snapshot.game == older)

        let backup = try Data(contentsOf: store.backupURL)
        let tamperedBackup = flippingByte(at: backup.count - 1, in: backup)
        try tamperedBackup.write(to: store.backupURL)
        #expect(throws: LocalSaveCipher.Failure.authenticationFailed) { try store.load() }
        #expect(try Data(contentsOf: store.backupURL) == tamperedBackup)
    }

    @Test(arguments: [6, 20, 45]) func everyHeaderRegionIsAuthenticated(index: Int) throws {
        let (store, directory) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sealed = try store.encode(starterGame())
        #expect(throws: LocalSaveCipher.Failure.authenticationFailed) { try store.decode(flippingByte(at: index, in: sealed)) }
    }

    @Test func foreignKeyAndNewerFormatAreNotTreatedAsCorruption() throws {
        let (store, directory) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let development = try LocalGameSaveStore(url: store.url).encode(starterGame())
        #expect(throws: LocalGameSaveStore.Failure.unknownSaveKey(0)) { try store.decode(development) }

        var newer = [UInt8](try store.encode(starterGame()))
        newer[4] = 2
        #expect(throws: LocalGameSaveStore.Failure.unsupportedVersion(2)) { try store.decode(Data(newer)) }

        let sameIDOtherKey = LocalSaveCipher(keyID: 7, keyBytes: Array(repeating: 0x24, count: 32))
        let forged = try sameIDOtherKey.seal(JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: starterGame())))
        #expect(throws: LocalSaveCipher.Failure.authenticationFailed) { try store.decode(forged) }
    }

    @Test func legacyPlaintextMigratesOnceAndIsSealedInPlace() throws {
        let (store, directory) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let game = starterGame()
        let plaintext = try JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: game))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try plaintext.write(to: store.url)
        try plaintext.write(to: store.backupURL)

        #expect(try store.load()?.snapshot.game == game)
        #expect(LocalSaveCipher.isEnvelope(try Data(contentsOf: store.url)))
        #expect(LocalSaveCipher.isEnvelope(try Data(contentsOf: store.backupURL)))

        let sealedOnly = LocalGameSaveStore(url: store.url, cipher: releaseLike, allowsLegacyPlaintext: false)
        #expect(try sealedOnly.load()?.snapshot.game == game)
    }

    @Test func plaintextSwapAfterMigrationIsRejectedAndPreserved() throws {
        let (store, directory) = temporaryStore(allowsLegacyPlaintext: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let plaintext = try JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: starterGame()))
        try plaintext.write(to: store.url)

        #expect(throws: LocalSaveCipher.Failure.malformed) { try store.load() }
        #expect(throws: LocalSaveCipher.Failure.malformed) { try store.decodeBackup(plaintext) }
        #expect(try Data(contentsOf: store.url) == plaintext)
    }

    @Test func legacyStacksAboveTheLimitMigrateAtTheLimit() throws {
        let (store, directory) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let plaintext = try JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: starterGame()))
        let json = String(decoding: plaintext, as: UTF8.self)
            .replacingOccurrences(of: "\"potion\",2", with: "\"potion\",150")

        #expect(try store.decode(Data(json.utf8)).game.inventory.quantity(of: .potion) == 99)
    }

    @Test func existingSaveAndBackupClampWalletToCurrentLimit() throws {
        let (store, directory) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let game = starterGame()
        let data = try sealedEdit(game) { $0["money"] = 1_234_567 }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: store.url)

        var expected = game
        expected.money = 999_999
        #expect(try store.load()?.snapshot.game == expected)
        #expect(try store.decodeBackup(data).game == expected)
        try store.save(expected)
        #expect(try store.load()?.snapshot.game == expected)
    }

    @Test func sealedEditsBreakingGameRulesAreRejected() throws {
        let (store, directory) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let game = starterGame()
        #expect(try store.decode(sealedEdit(game) { _ in }).game == game)

        let edits: [(inout [String: Any]) -> Void] = [
            { $0["money"] = -1 },
            { $0["inventory"] = ["stacks": ["potion", 100]] },
            { $0["earnedGymBadges"] = [["badge": "cascade", "earnedAt": 0]] },
            { game in
                var pets = game["pokemon"] as? [[String: Any]] ?? []
                var progression = pets[0]["progression"] as? [String: Any] ?? [:]
                progression["profile"] = ["speciesName": "Bulbasaur", "level": 60, "experience": 500]
                pets[0]["progression"] = progression
                game["pokemon"] = pets
            },
            { game in
                let pets = game["pokemon"] as? [[String: Any]] ?? []
                game["pokemon"] = Array(repeating: pets[0], count: 2)
            },
        ]
        for edit in edits {
            #expect(throws: LocalGameSaveStore.Failure.invalidGame) { try store.decode(sealedEdit(game, edit)) }
        }
    }

    @Test func purchasesStopAtTheStackLimit() throws {
        var inventory = Inventory(stacks: [.potion: 98])
        inventory.add(.potion, count: 5)
        #expect(inventory.quantity(of: .potion) == Inventory.maximumQuantity)

        let (store, directory) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        var game = try store.decode(sealedEdit(starterGame()) {
            $0["money"] = 10_000
            $0["inventory"] = ["stacks": ["antidote", 98]]
        }).game
        let boughtLast = game.purchase(.antidote)
        let boughtBeyondLimit = game.purchase(.antidote)
        #expect(boughtLast && !boughtBeyondLimit)
        #expect(game.inventory.quantity(of: .antidote) == 99 && game.money == 9_900)
    }
}
