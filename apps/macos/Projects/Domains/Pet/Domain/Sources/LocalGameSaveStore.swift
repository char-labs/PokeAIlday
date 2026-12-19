import Darwin
import Foundation

/// A separate local profile file; never reads or rewrites the online defaults/outbox.
/// Files are sealed with `LocalSaveCipher`; legacy plaintext is accepted only while migrating.
public struct LocalGameSaveStore: Sendable {
    public enum Failure: Error, Equatable {
        case unsupportedVersion(Int)
        case unknownSaveKey(Int)
        case onlineSave
        case invalidGame
    }
    public struct Snapshot: Codable, Equatable {
        public let schemaVersion: Int
        public let game: TrainerGame
        /// 2 adds PC storage, 3 the Johto species and moves. Older apps refuse a newer version instead of re-saving
        /// without what they cannot read, so a save without Johto data stays 2 and still opens in them.
        public static let currentVersion = 3
        public init(game: TrainerGame) { schemaVersion = game.holdsJohtoData ? 3 : 2; self.game = game }
    }
    public struct Loaded {
        public let snapshot: Snapshot
        public let recoveredFromBackup: Bool
    }
    public let url: URL
    public let cipher: LocalSaveCipher
    public let allowsLegacyPlaintext: Bool
    public var backupURL: URL { url.appendingPathExtension("backup") }
    public init(url: URL, cipher: LocalSaveCipher = .development, allowsLegacyPlaintext: Bool = true) {
        self.url = url
        self.cipher = cipher
        self.allowsLegacyPlaintext = allowsLegacyPlaintext
    }

    /// Reads a stored save: sealed envelopes always, legacy plaintext only while migration is allowed.
    public func decode(_ data: Data) throws -> Snapshot {
        if LocalSaveCipher.isEnvelope(data) { return try validate(open(data)) }
        guard allowsLegacyPlaintext else { throw LocalSaveCipher.Failure.malformed }
        return try validate(data, clampingLegacyInventory: true)
    }

    /// Exported backups must be sealed; a plaintext file is never imported.
    public func decodeBackup(_ data: Data) throws -> Snapshot {
        guard LocalSaveCipher.isEnvelope(data) else { throw LocalSaveCipher.Failure.malformed }
        return try validate(open(data))
    }

    /// Bound the picker input before reading the ciphertext, even when the file grows during the read.
    static let maximumBackupBytes = 64 * 1024 * 1024

    public func decodeBackup(at url: URL) throws -> Snapshot {
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size >= LocalSaveCipher.headerLength + LocalSaveCipher.tagLength,
              info.st_size <= Self.maximumBackupBytes else { throw LocalSaveCipher.Failure.malformed }
        let size = Int(info.st_size)
        guard let prefix = try handle.read(upToCount: LocalSaveCipher.magic.count),
              LocalSaveCipher.isEnvelope(prefix) else { throw LocalSaveCipher.Failure.malformed }
        var data = prefix
        while data.count < size {
            guard let chunk = try handle.read(upToCount: min(256 * 1024, size - data.count)), !chunk.isEmpty
            else { throw LocalSaveCipher.Failure.malformed }
            data.append(chunk)
        }
        if let extra = try handle.read(upToCount: 1), !extra.isEmpty { throw LocalSaveCipher.Failure.malformed }
        return try decodeBackup(data)
    }

    public func encode(_ game: TrainerGame) throws -> Data {
        let plaintext = try JSONEncoder().encode(Snapshot(game: game))
        _ = try validate(plaintext)
        return try cipher.seal(plaintext)
    }

    private func open(_ data: Data) throws -> Data {
        do { return try cipher.open(data) }
        catch LocalSaveCipher.Failure.unsupportedFormat(let version) { throw Failure.unsupportedVersion(version) }
        catch LocalSaveCipher.Failure.unknownKey(let keyID) { throw Failure.unknownSaveKey(keyID) }
    }

    private func validate(_ data: Data, clampingLegacyInventory: Bool = false) throws -> Snapshot {
        // Check the envelope before decoding a potentially newer game's shape.
        struct Version: Decodable { let schemaVersion: Int }
        let version = try JSONDecoder().decode(Version.self, from: data).schemaVersion
        guard (1...Snapshot.currentVersion).contains(version) else { throw Failure.unsupportedVersion(version) }
        let decoded = try JSONDecoder().decode(Snapshot.self, from: data)
        var game = clampingLegacyInventory ? decoded.game.clampingLegacyInventory() : decoded.game
        if version == 1 {
            guard game.storage.isWellFormed else { throw Failure.invalidGame }
            let incoming = max(0, game.pokemon.count - TrainerGame.maximumPokemonCount) + (game.pendingCapturedPokemon == nil ? 0 : 1)
            let available = game.storage.boxes.reduce(0) { $0 + PokemonStorage.slotsPerBox - $1.count }
            guard incoming <= available else { throw Failure.invalidGame }
            game.migrateIntoStorage()
        }
        let snapshot = version == 1 || clampingLegacyInventory ? Snapshot(game: game) : decoded
        guard !snapshot.game.serverAuthority, snapshot.game.activitySyncVersion == 0 else { throw Failure.onlineSave }
        guard Self.isLegal(snapshot.game) else { throw Failure.invalidGame }
        return snapshot
    }

    static func ownedPokemon(in game: TrainerGame) -> [GamePokemon] {
        game.pokemon + game.storage.allPokemon + [game.pendingCapturedPokemon].compactMap { $0 }
    }

    /// Every Pokémon the save holds outside a trade record: owned, waiting to be met and in battle.
    static func heldPokemon(in game: TrainerGame) -> [GamePokemon] {
        ownedPokemon(in: game) + [game.pendingEncounter?.pokemon, game.battle?.wild].compactMap { $0 }
            + (game.battle?.gym?.remainingOpponents ?? []) + (game.pendingEncounter?.trainer?.remainingOpponents ?? [])
    }

    static func isLegal(_ game: TrainerGame) -> Bool {
        let owned = ownedPokemon(in: game)
        let pets = heldPokemon(in: game)
        let badges = game.earnedGymBadges.map(\.badge)
        return game.money >= 0 && game.money <= TrainerGame.maximumMoney && game.pokemon.count <= game.partyRoom
            && Set(owned.map(\.id)).count == owned.count
            && (game.egg.map { LocalWildEncounterPolicy.babies.contains($0.dexNumber)
                && (0...GameEgg.cycles(of: $0.dexNumber) * GameEgg.tokensPerCycle).contains($0.remainingTokens) } ?? true)
            && game.unownForms.allSatisfy(UnownForm.all.contains) && Set(game.unownForms).count == game.unownForms.count
            && game.storage.isWellFormed
            && (game.pokemon.isEmpty ? game.activeID == nil : game.pokemon.contains(where: { $0.id == game.activeID }))
            && badges == Array(GymBadge.allCases.prefix(badges.count))
            && game.inventory.isWithinLimits
            && (0...60).contains(game.localDesktopXP) && (0..<60).contains(game.localDesktopSeconds)
            && pets.allSatisfy(isLegal)
            && (game.pendingEncounter?.trainer.map { $0.trainerClass != nil && $0.remainingOpponents.count < LocalTrainerClass.maximumPartySize } ?? true)
            && (game.unsettledTrade.map { isLegal($0.given) && !owned.contains(where: { $0.id == game.unsettledTrade?.given.id }) } ?? true)
            && game.recentTradeIDs.count <= TrainerGame.tradeHistoryLimit
            && game.recentLinkBattleIDs.count <= TrainerGame.linkBattleHistoryLimit
            && game.linkBattleRecords.values.allSatisfy { $0.wins >= 0 && $0.losses >= 0 && $0.draws >= 0 }
            && game.blockedTraders.count <= TrainerGame.blockedTraderLimit
    }

    static func isLegal(_ pet: GamePokemon) -> Bool {
        let profile = pet.progression.profile
        return (1...100).contains(profile.level) && KantoSpecies.species(named: pet.name) != nil
            // Levels never outrun normalized experience (100 per level); starters begin at Lv.5.
            && (0...10_000).contains(profile.experience) && profile.level <= max(5, profile.experience / 100)
            && pet.hp >= 0 && pet.hp <= pet.maxHP && pet.moves.count <= 4
            && (pet.unownForm.map { pet.name == "Unown" && UnownForm.all.contains($0) } ?? true)
            && pet.moves.allSatisfy { $0.pp >= 0 && $0.pp <= $0.maxPP && $0.maxPP > 0 && $0.maxPP <= 100 }
            && (pet.serverStats.map { $0.values.count == 6 && $0.ivs.count == 6 && $0.ivs.allSatisfy { (0...31).contains($0) } && $0.values.allSatisfy { (1...1000).contains($0) } } ?? true)
    }

    public func load() throws -> Loaded? {
        guard let loaded = try loadSnapshot() else { return nil }
        try sealLegacyPlaintext()
        return loaded
    }

    private func loadSnapshot() throws -> Loaded? {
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

    /// One-time migration: readable plaintext files are rewritten sealed; unreadable ones stay untouched.
    private func sealLegacyPlaintext() throws {
        guard allowsLegacyPlaintext else { return }
        for file in [url, backupURL] where FileManager.default.fileExists(atPath: file.path) {
            let data = try Data(contentsOf: file)
            guard !LocalSaveCipher.isEnvelope(data), let snapshot = try? decode(data) else { continue }
            try encode(snapshot.game).write(to: file, options: .atomic)
        }
    }

    /// Explicit restore preserves even an unreadable or newer primary for manual recovery.
    public func restore(_ game: TrainerGame) throws {
        let data = try encode(game)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            let previous = try Data(contentsOf: url)
            let archive = url.appendingPathExtension("before-restore-\(UUID().uuidString)")
            if let readable = try? decode(previous) {
                let sealed = try encode(readable.game)
                try sealed.write(to: archive, options: .atomic)
                try sealed.write(to: backupURL, options: .atomic)
            } else {
                try previous.write(to: archive, options: .atomic)
            }
        }
        try data.write(to: url, options: .atomic)
    }

    public func save(_ game: TrainerGame) throws {
        let data = try encode(game)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let backup = try previousGoodData() {
            try backup.write(to: backupURL, options: .atomic)
        }
        try data.write(to: url, options: .atomic)
    }

    private func previousGoodData() throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let previous = try Data(contentsOf: url)
        do {
            let readable = try decode(previous)
            return try LocalSaveCipher.isEnvelope(previous) ? previous : encode(readable.game)
        } catch let error as Failure { throw error }
        catch is DecodingError, is LocalSaveCipher.Failure {
            // A recoverable corrupt primary must not overwrite the good backup.
            _ = try decode(Data(contentsOf: backupURL))
            return nil
        }
    }

    /// Writes both payloads on the destination volume without modifying either live save.
    public func prepareSave(_ game: TrainerGame) throws -> PreparedSave {
        let data = try encode(game)
        let manager = FileManager.default
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let backup = try previousGoodData()
        let directory = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        let prepared = PreparedSave(directory: directory, destination: url, hasBackup: backup != nil)
        try data.write(to: prepared.primary)
        try backup?.write(to: prepared.backup)
        return prepared
    }

    public final class PreparedSave: Sendable {
        private let directory: URL
        private let destination: URL
        private let hasBackup: Bool
        fileprivate var primary: URL { directory.appendingPathComponent("primary") }
        fileprivate var backup: URL { directory.appendingPathComponent("backup") }

        fileprivate init(directory: URL, destination: URL, hasBackup: Bool) {
            self.directory = directory
            self.destination = destination
            self.hasBackup = hasBackup
        }

        deinit {
            let directory = directory
            DispatchQueue.global(qos: .utility).async { try? FileManager.default.removeItem(at: directory) }
        }

        /// Called once, while the owner still holds the game revision used to prepare this save.
        public func commit() throws {
            func replace(_ source: URL, _ target: URL) throws {
                guard rename(source.path, target.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            }
            if hasBackup { try replace(backup, destination.appendingPathExtension("backup")) }
            try replace(primary, destination)
        }
    }
}

public extension TrainerGame {
    /// Whether apps before the Johto species could not read this save: a species above #151 or one of the new moves
    /// anywhere a Pokémon is kept, or a Johto species in the Pokédex and encounter lists. Such a save is version 3.
    var holdsJohtoData: Bool {
        let pets = LocalGameSaveStore.heldPokemon(in: self) + [unsettledTrade?.given].compactMap { $0 }
        return pets.contains(where: \.holdsJohtoData)
            || (caughtSpecies + recentWildSpecies + wildCaughtUniqueSpecies).contains { $0 > PokemonLegality.kantoAppsLastDex }
            || inventory.holdsJohtoItems || !roamingLegends.isEmpty || egg != nil
            // An older app would drop these on re-save: a Johto start would read as Kanto, a taken reward would come back.
            || starterRegion == .johto || hasReceivedRedReward || !earnedJohtoBadges.isEmpty || lastSilverBattleAt != nil
    }
}

extension GamePokemon {
    var holdsJohtoData: Bool {
        (KantoSpecies.species(named: name)?.dexNumber ?? 0) > PokemonLegality.kantoAppsLastDex
            || (learning?.species ?? 0) > PokemonLegality.kantoAppsLastDex
            || (moves + (learning?.pending ?? [])).contains { $0.moveId.map(LocalMoveCatalog.johtoMoveIDs.contains) ?? false }
    }
}
