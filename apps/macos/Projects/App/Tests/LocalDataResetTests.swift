import Foundation
import PetDomain
import Testing

/// Spec 2026-12-21-local-data-reset: the save is copied beside it, then the save and its backup are removed.
struct LocalDataResetTests {
    @Test func keepsOneCopyAndRemovesTheSaveAndItsBackup() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("reset-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalGameSaveStore(url: folder.appendingPathComponent("game.json"))
        try store.save(TrainerGame())
        try store.save(TrainerGame()) // The second save leaves a backup beside the save.
        let original = try Data(contentsOf: store.url)

        try TokenUsageStore.removeLocalSave(store, now: Date(timeIntervalSince1970: 1_800_000_000))

        let copy = folder.appendingPathComponent("before-reset-1800000000.pokeaildaysave")
        #expect(try Data(contentsOf: copy) == original)
        #expect(!FileManager.default.fileExists(atPath: store.url.path))
        #expect(!FileManager.default.fileExists(atPath: store.backupURL.path))
        #expect(try store.load() == nil)
    }

    @Test func leavesTheFolderAloneWithoutASave() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("reset-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalGameSaveStore(url: folder.appendingPathComponent("game.json"))

        try TokenUsageStore.removeLocalSave(store, now: Date())

        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}
