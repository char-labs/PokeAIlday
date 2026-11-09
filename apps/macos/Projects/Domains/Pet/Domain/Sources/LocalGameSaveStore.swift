import Foundation

/// A separate local profile file; never reads or rewrites the online defaults/outbox.
public struct LocalGameSaveStore {
    public enum Failure: Error, Equatable {
        case unsupportedVersion(Int)
        case onlineSave
        case invalidGame
    }
    public struct Snapshot: Codable, Equatable {
        public let schemaVersion: Int
        public let game: TrainerGame
        public init(game: TrainerGame) { schemaVersion = 1; self.game = game }
    }
    public struct Loaded {
        public let snapshot: Snapshot
        public let recoveredFromBackup: Bool
    }
    public let url: URL
    public var backupURL: URL { url.appendingPathExtension("backup") }
    public init(url: URL) { self.url = url }

    public func decode(_ data: Data) throws -> Snapshot {
        // Check the envelope before decoding a potentially newer game's shape.
        struct Version: Decodable { let schemaVersion: Int }
        let version = try JSONDecoder().decode(Version.self, from: data).schemaVersion
        guard version == 1 else { throw Failure.unsupportedVersion(version) }
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        guard !snapshot.game.serverAuthority, snapshot.game.activitySyncVersion == 0 else { throw Failure.onlineSave }
        let game = snapshot.game
        let pets = game.pokemon + [game.pendingCapturedPokemon, game.pendingEncounter?.pokemon, game.battle?.wild].compactMap { $0 }
            + (game.battle?.gym?.remainingOpponents ?? [])
        guard game.money >= 0, game.money <= TrainerGame.maximumMoney, game.pokemon.count <= TrainerGame.maximumPokemonCount,
              Set(game.pokemon.map(\.id)).count == game.pokemon.count,
              game.pokemon.isEmpty ? game.activeID == nil : game.pokemon.contains(where: { $0.id == game.activeID }),
              game.earnedGymBadges.count <= 8, (0...60).contains(game.localDesktopXP),
              (0..<60).contains(game.localDesktopSeconds),
              pets.allSatisfy({ pet in
                  (1...100).contains(pet.progression.profile.level) && KantoSpecies.species(named: pet.name) != nil &&
                  pet.hp >= 0 && pet.hp <= pet.maxHP && pet.moves.count <= 4 &&
                  pet.moves.allSatisfy { $0.pp >= 0 && $0.pp <= $0.maxPP && $0.maxPP > 0 && $0.maxPP <= 100 } &&
                  (pet.serverStats.map { $0.values.count == 6 && $0.ivs.count == 6 && $0.ivs.allSatisfy { (0...31).contains($0) } && $0.values.allSatisfy { (1...1000).contains($0) } } ?? true)
              }) else { throw Failure.invalidGame }
        return snapshot
    }

    public func load() throws -> Loaded? {
        let exists = FileManager.default.fileExists(atPath: url.path)
        if exists {
            do { return Loaded(snapshot: try decode(Data(contentsOf: url)), recoveredFromBackup: false) }
            catch let error as Failure { throw error }
            catch {
                guard FileManager.default.fileExists(atPath: backupURL.path) else { throw error }
            }
        }
        if FileManager.default.fileExists(atPath: backupURL.path) {
            return Loaded(snapshot: try decode(Data(contentsOf: backupURL)), recoveredFromBackup: true)
        }
        return nil
    }

    /// Explicit restore preserves even an unreadable or newer primary for manual recovery.
    public func restore(_ game: TrainerGame) throws {
        let data = try JSONEncoder().encode(Snapshot(game: game))
        _ = try decode(data)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            let previous = try Data(contentsOf: url)
            let archive = url.appendingPathExtension("before-restore-\(UUID().uuidString)")
            try previous.write(to: archive, options: .atomic)
            if (try? decode(previous)) != nil { try previous.write(to: backupURL, options: .atomic) }
        }
        try data.write(to: url, options: .atomic)
    }

    public func save(_ game: TrainerGame) throws {
        let data = try JSONEncoder().encode(Snapshot(game: game))
        _ = try decode(data)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            let previous = try Data(contentsOf: url)
            do {
                _ = try decode(previous)
                try previous.write(to: backupURL, options: .atomic)
            } catch let error as Failure { throw error }
            catch is DecodingError {
                // A recoverable corrupt primary must not overwrite the good backup.
                _ = try decode(Data(contentsOf: backupURL))
            }
        }
        try data.write(to: url, options: .atomic)
    }
}
