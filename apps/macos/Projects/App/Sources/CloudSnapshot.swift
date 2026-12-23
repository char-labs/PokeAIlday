import CryptoKit
import Foundation
import PetDomain

/// Cloud format 1 deliberately differs from both LocalGameSaveStore's sealed envelope and the legacy server snapshot.
struct CloudSnapshot: Sendable {
    enum Issue: Error { case incompatible, busy, changed }
    private static let fields: Set<String> = [
        "pokemon", "pendingCapturedPokemon", "storage", "nicknameOfferID", "trainer", "adventureStartedAt",
        "activeID", "money", "inventory", "hasAnnouncedEvolutionStones", "hasReceivedExpShare", "hasReceivedJohtoGymMachines",
        "starterRegion", "hasReceivedRedReward", "metSpecialTrainers", "defeatedSpecialTrainers", "earnedGymBadges",
        "earnedJohtoBadges", "rematchWins", "leagueWins", "redReturned", "lastSilverBattleAt", "bossTrainerItems",
        "gymProgress", "caughtSpecies", "wildCaughtUniqueSpecies", "legendaryEncounterCount", "localWildEncountersSinceTrainer",
        "recentWildSpecies", "roamingLegends", "egg", "unownForms", "lastFreeRestAt", "centerHealTokens", "battlePoints",
        "encounterXP", "encounterProgressRemainder", "encounterProgressVersion", "pendingEncounter", "battle", "lastResolvedAt",
        "starterPokemonID"
    ]
    let data: Data
    var fingerprint: Data { Data(SHA256.hash(data: data)) }

    private static func object(_ bytes: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { throw Issue.incompatible }
        return object
    }

    /// A party member, opponent or boxed Pokémon can each carry a progression counter. Egg and center cooldowns
    /// are in-game gauges. They must survive transport without exposing the reader's session totals.
    private static func sanitize(_ value: Any, restoring: Bool = false) -> Any {
        if let list = value as? [Any] { return list.map { sanitize($0, restoring: restoring) } }
        guard var fields = value as? [String: Any] else { return value }
        fields = fields.filter { !$0.key.hasPrefix("analytics") && $0.key != "processedTokenCount" }
        // Swift encodes the enum-keyed Inventory dictionary as alternating key/value entries. Its iteration
        // order changes on decode, which would otherwise make two identical saves appear to diverge.
        if let entries = fields["stacks"] as? [Any], entries.count.isMultiple(of: 2) {
            var pairs: [(String, Any)] = []
            for index in stride(from: 0, to: entries.count, by: 2) {
                guard let key = entries[index] as? String else { return value }
                pairs.append((key, entries[index + 1]))
            }
            fields["stacks"] = pairs.sorted { $0.0 < $1.0 }.flatMap { [$0.0, $0.1] as [Any] }
        }
        if fields["profile"] != nil && fields["queuedLevelUps"] != nil {
            fields.removeValue(forKey: "remainingTokens")
            if restoring { fields["processedTokenCount"] = 0 }
        }
        return fields.mapValues { sanitize($0, restoring: restoring) }
    }

    init(_ game: TrainerGame) throws {
        guard !game.serverAuthority, game.activitySyncVersion == 0, game.unsettledTrade == nil else { throw Issue.busy }
        let fields = try Self.object(JSONEncoder().encode(game)).filter { Self.fields.contains($0.key) }
        data = try JSONSerialization.data(withJSONObject: Self.sanitize(fields), options: .sortedKeys)
        guard data.count <= 2 * 1024 * 1024 else { throw Issue.incompatible }
    }

    private init(state: [String: Any]) throws {
        guard Set(state.keys).isSubset(of: Self.fields) else { throw Issue.incompatible }
        data = try JSONSerialization.data(withJSONObject: Self.sanitize(state), options: .sortedKeys)
    }

    static func read(_ response: Data) throws -> (version: Int, snapshot: Self) {
        let envelope = try object(response)
        guard envelope["schemaVersion"] as? Int == 1, let version = envelope["version"] as? Int, version > 0,
              let state = envelope["state"] as? [String: Any] else { throw Issue.incompatible }
        return (version, try Self(state: state))
    }

    func writeBody(version: Int) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["expectedVersion": version, "schemaVersion": 1, "state": Self.object(data)])
    }

    /// Credentials, token baselines, analytics and nearby records belong to this Mac. The downloaded payload
    /// cannot supply these fields. Validate the reconstructed save with the same checks as a local backup.
    func restoring(over local: TrainerGame, in store: LocalGameSaveStore) throws -> TrainerGame {
        var state = try Self.object(JSONEncoder().encode(local)).filter { !Self.fields.contains($0.key) }
        state.removeValue(forKey: "encounterDesktopUnits")
        state["message"] = ""
        for (key, value) in try Self.object(data) { state[key] = Self.sanitize(value, restoring: true) }
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: state))
        _ = try store.encode(restored)
        return restored
    }

    /// The review folder is user-accessible. Both sealed files must still represent the reviewed saves.
    static func verifyBackups(at folder: URL, local: CloudSnapshot, remote: TrainerGame, in store: LocalGameSaveStore) throws -> Bool {
        let mac = try store.decodeBackup(at: folder.appendingPathComponent("mac.pokeaildaysave")).game
        let cloud = try store.decodeBackup(at: folder.appendingPathComponent("cloud.pokeaildaysave")).game
        return try CloudSnapshot(mac).fingerprint == local.fingerprint
            && CloudSnapshot(cloud).fingerprint == CloudSnapshot(remote).fingerprint
    }

    static func backup(_ local: TrainerGame, _ remote: TrainerGame, in store: LocalGameSaveStore) throws -> URL {
        let root = store.url.deletingLastPathComponent().appendingPathComponent("cloud-conflicts/\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for (label, game) in [("mac", local), ("cloud", remote)] {
            let file = root.appendingPathComponent("\(label).pokeaildaysave")
            try store.encode(game).write(to: file, options: .atomic)
            _ = try store.decodeBackup(at: file)
        }
        return root
    }
}
