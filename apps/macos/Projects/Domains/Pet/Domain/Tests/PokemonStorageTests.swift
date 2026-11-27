import Foundation
import Testing
@testable import PetDomain

struct PokemonStorageTests {
    /// A local game whose party is `count` copies of a starter with distinct IDs.
    private func game(party count: Int, fainted: Set<Int> = [], pending: Bool = false) throws -> TrainerGame {
        var starter = TrainerGame()
        starter.chooseLocalStarter("Bulbasaur", seed: 1)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(starter)) as? [String: Any])
        let template = try #require((object["pokemon"] as? [[String: Any]])?.first)
        let pets: [[String: Any]] = (0..<count).map { index in
            var pet = template
            pet["id"] = UUID().uuidString
            if fainted.contains(index) { pet["hp"] = 0 }
            return pet
        }
        object["pokemon"] = pets
        object["activeID"] = pets[0]["id"]
        if pending { var extra = template; extra["id"] = UUID().uuidString; object["pendingCapturedPokemon"] = extra }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: object))
    }

    @Test func depositAndWithdrawMoveBetweenPartyAndBoxAndKeepTheActiveInTheParty() throws {
        var game = try game(party: 3)
        let lead = game.pokemon[0].id
        #expect(game.deposit(partyIndex: 0, toBox: 2) == nil)
        #expect(game.pokemon.count == 2 && game.storage.boxes[2].slots[0]?.id == lead)
        #expect(game.activeID == game.pokemon[0].id)
        #expect(game.withdraw(box: 2, slot: 0) == nil)
        #expect(game.pokemon.last?.id == lead && game.storage.boxes[2].count == 0)
    }

    @Test func thePartyKeepsOneHealthyPokemon() throws {
        var single = try game(party: 1)
        #expect(single.deposit(partyIndex: 0, toBox: 0) == .lastHealthy)
        #expect(single.release(at: .party(0)) == .lastHealthy)
        var mixed = try game(party: 2, fainted: [1])
        #expect(mixed.deposit(partyIndex: 0, toBox: 0) == .lastHealthy)
        #expect(mixed.deposit(partyIndex: 1, toBox: 0) == nil) // HGSS: a fainted Pokémon may always leave.
        // Swapping the only healthy one for a fainted boxed one would leave nobody to fight.
        var swap = try game(party: 2, fainted: [1])
        #expect(swap.deposit(partyIndex: 1, toBox: 0) == nil)
        _ = swap.withdraw(box: 0, slot: 0)
        #expect(swap.move(from: .party(1), to: .box(0, 0)) == nil)
        #expect(swap.move(from: .box(0, 0), to: .party(0)) == .lastHealthy)
    }

    @Test func moveSwapsOccupiedSlotsAcrossBoxesAndTheParty() throws {
        var game = try game(party: 4)
        let (a, b) = (game.pokemon[2].id, game.pokemon[3].id)
        _ = game.deposit(partyIndex: 3, toBox: 0)
        _ = game.deposit(partyIndex: 2, toBox: 5)
        #expect(game.move(from: .box(0, 0), to: .box(5, 0)) == nil)
        #expect(game.storage.boxes[0].slots[0]?.id == a && game.storage.boxes[5].slots[0]?.id == b)
        #expect(game.move(from: .box(5, 0), to: .box(17, 29)) == nil)
        #expect(game.storage.boxes[5].slots[0] == nil && game.storage.boxes[17].slots[29]?.id == b)
        let partyFirst = game.pokemon[1].id
        #expect(game.move(from: .party(1), to: .box(17, 29)) == nil)
        #expect(game.pokemon[1].id == b && game.storage.boxes[17].slots[29]?.id == partyFirst)
        #expect(game.move(from: .box(0, 0), to: .party(game.pokemon.count)) == nil)
        #expect(game.pokemon.last?.id == a)
        #expect(game.move(from: .box(3, 3), to: .party(0)) == .empty)
        #expect(game.move(from: .box(18, 0), to: .party(0)) == .invalid)
    }

    @Test func releaseRemovesFromBoxOrPartyAndReassignsTheActive() throws {
        var game = try game(party: 2)
        let lead = game.pokemon[0].id
        #expect(game.release(at: .party(0)) == nil)
        #expect(!game.pokemon.contains { $0.id == lead } && game.activeID == game.pokemon[0].id)
        var boxed = try self.game(party: 3)
        _ = boxed.deposit(partyIndex: 2, toBox: 1)
        #expect(boxed.release(at: .box(1, 0)) == nil && boxed.storage.allPokemon.isEmpty)
    }

    @Test func fullPartyCapturesFillFromBoxOneAndReuseEarlierGaps() throws {
        var game = try game(party: 6)
        game.selectBox(4)
        let pet = game.pokemon[0]
        let template = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(pet)) as? [String: Any])
        func fresh() throws -> GamePokemon {
            var object = template
            object["id"] = UUID().uuidString
            return try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: object))
        }
        let first = try fresh()
        let firstDestination = game.storeCaptured(first)
        let transfer = try #require(firstDestination)
        #expect(transfer.box == 0 && game.storage.currentBox == 0)
        #expect(game.storage.boxes[0].slots[0]?.id == first.id && game.storage.boxes[4].count == 0)
        let message = TrainerGame.transferMessage(first, box: transfer.box, previous: transfer.previous, storage: game.storage)
        #expect(message.contains("박스 1") && !message.contains("가득"))
        for slot in 1..<PokemonStorage.slotsPerBox {
            let caught = try fresh()
            let stored = game.storeCaptured(caught)
            #expect(stored?.box == 0 && game.storage.boxes[0].slots[slot]?.id == caught.id)
        }
        let nextDestination = game.storeCaptured(try fresh())
        let overflow = try #require(nextDestination)
        #expect(overflow.box == 1 && game.storage.currentBox == 1)
        let fullMessage = TrainerGame.transferMessage(pet, box: overflow.box, previous: overflow.previous, storage: game.storage)
        #expect(fullMessage.contains("박스 1") && fullMessage.contains("박스 2") && fullMessage.contains("가득"))
        #expect(game.release(at: .box(0, 8)) == nil)
        let next = try fresh()
        let refilled = game.storeCaptured(next)
        #expect(refilled?.box == 0 && game.storage.boxes[0].slots[8]?.id == next.id)
        while game.storeCaptured(try fresh()) != nil {}
        #expect(game.storage.isFull && !game.canStoreCapture)
    }

    @Test func schemaOneRejectsDamagedBoxesBeforeMovingThePartyOverflow() throws {
        let legacy = try game(party: 7, pending: true)
        var root = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: legacy))) as? [String: Any])
        var payload = try #require(root["game"] as? [String: Any])
        payload["storage"] = ["currentBox": 0, "boxes": []] as [String: Any]
        root["game"] = payload
        root["schemaVersion"] = 1
        let data = try JSONSerialization.data(withJSONObject: root)
        let store = LocalGameSaveStore(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        #expect(throws: LocalGameSaveStore.Failure.invalidGame) { try store.decode(data) }
    }

    @Test func schemaOneSavesMoveThePendingCaptureAndOverflowIntoBoxOne() throws {
        let legacy = try game(party: 8, pending: true)
        let overflow = legacy.pokemon[6...].map(\.id) + [try #require(legacy.pendingCapturedPokemon).id]
        var root = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: legacy))) as? [String: Any])
        root["schemaVersion"] = 1
        let store = LocalGameSaveStore(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let migrated = try store.decode(JSONSerialization.data(withJSONObject: root)).game
        #expect(migrated.pokemon.count == 6 && migrated.pendingCapturedPokemon == nil)
        #expect(migrated.storage.boxes[0].slots.prefix(3).map { $0?.id } == overflow)
        #expect(!migrated.requiresRosterCapacityResolution())
        #expect(try store.decode(store.encode(migrated)).schemaVersion == 2)
        root["schemaVersion"] = 3
        #expect(throws: LocalGameSaveStore.Failure.unsupportedVersion(3)) { try store.decode(JSONSerialization.data(withJSONObject: root)) }
    }

    @Test func saveRejectsAPokemonInBothThePartyAndABox() throws {
        var game = try game(party: 2)
        _ = game.deposit(partyIndex: 1, toBox: 0)
        let store = LocalGameSaveStore(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        #expect(try store.decode(store.encode(game)).game == game)
        var root = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: game))) as? [String: Any])
        var object = try #require(root["game"] as? [String: Any])
        var pets = try #require(object["pokemon"] as? [[String: Any]])
        let storage = try #require(object["storage"] as? [String: Any])
        let boxed = try #require(((storage["boxes"] as? [[String: Any]])?.first?["slots"] as? [Any])?.first as? [String: Any])
        pets.append(boxed)
        object["pokemon"] = pets
        root["game"] = object
        #expect(throws: LocalGameSaveStore.Failure.invalidGame) { try store.decode(JSONSerialization.data(withJSONObject: root)) }
    }

    @Test func boxesTakeAnEightCharacterNameAndOneOfSixteenWallpapers() throws {
        var game = try game(party: 1)
        #expect(game.storage.wallpaper(of: 17) == 1 && game.storage.name(of: 2) == "박스 3")
        #expect(game.renameBox(2, to: "  전설의포켓몬보관함  ") == nil)
        #expect(game.storage.name(of: 2) == "전설의포켓몬보관")
        #expect(game.renameBox(2, to: "   ") == nil && game.storage.boxes[2].name == nil)
        #expect(game.setWallpaper(2, to: 12) == nil && game.storage.wallpaper(of: 2) == 12)
        #expect(game.setWallpaper(2, to: 2) == nil && game.storage.boxes[2].wallpaper == nil)
        #expect(game.setWallpaper(2, to: 16) == .invalid && game.renameBox(18, to: "x") == .invalid)
        _ = game.renameBox(0, to: "풀"); _ = game.setWallpaper(0, to: 14)
        let store = LocalGameSaveStore(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        #expect(try store.decode(store.encode(game)).game.storage == game.storage)
        var root = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: game))) as? [String: Any])
        var object = try #require(root["game"] as? [String: Any])
        var storage = try #require(object["storage"] as? [String: Any])
        var boxes = try #require(storage["boxes"] as? [[String: Any]])
        boxes[0]["wallpaper"] = 16
        storage["boxes"] = boxes; object["storage"] = storage; root["game"] = object
        #expect(throws: LocalGameSaveStore.Failure.invalidGame) { try store.decode(JSONSerialization.data(withJSONObject: root)) }
    }
}
