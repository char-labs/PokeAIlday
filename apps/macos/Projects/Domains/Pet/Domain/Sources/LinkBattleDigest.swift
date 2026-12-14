import CryptoKit
import Foundation

/// The per-turn summary both apps compare. It must not depend on the display language or on
/// per-process hash order: `log` is dropped, and every `[UUID: …]` and `Set` (which encode as arrays
/// in hash order) is replaced by an array sorted by UUID string before `.sortedKeys` JSON is hashed.
public enum LinkBattleDigest {
    private struct Entry<Value: Encodable>: Encodable { let id: String; let value: Value }

    private struct Snapshot: Encodable {
        let party: [GamePokemon]
        let activeID: UUID?
        let battle: BattleState?
        let participantsByOpponent: [Entry<[String]>]?
        let participantIDs: [String]?
        let awardedOpponentIDs: [String]?
        let opponentSleepTurns: [Entry<Int>]?
    }

    private static func sorted(_ ids: Set<UUID>?) -> [String]? { ids?.map(\.uuidString).sorted() }

    public static func make(_ game: TrainerGame) -> String {
        SHA256.hash(data: encoded(game)).map { String(format: "%02x", $0) }.joined()
    }

    /// The bytes `make` hashes; the Windows fixtures keep them to show where two engines part.
    static func encoded(_ game: TrainerGame) -> Data {
        let original = game.battle
        var battle = original
        battle?.log = ""
        battle?.experienceParticipantsByOpponent = nil
        battle?.experienceParticipantIDs = nil
        battle?.experienceAwardedOpponentIDs = nil
        battle?.gym?.opponentSleepTurns = nil
        let snapshot = Snapshot(
            party: game.pokemon, activeID: game.activeID, battle: battle,
            participantsByOpponent: original?.experienceParticipantsByOpponent?
                .map { Entry(id: $0.key.uuidString, value: sorted($0.value) ?? []) }.sorted { $0.id < $1.id },
            participantIDs: sorted(original?.experienceParticipantIDs),
            awardedOpponentIDs: sorted(original?.experienceAwardedOpponentIDs),
            opponentSleepTurns: original?.gym?.opponentSleepTurns?
                .map { Entry(id: $0.key.uuidString, value: $0.value) }.sorted { $0.id < $1.id })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // Every field is plain Codable data; a failure must not hash empty data on both sides and "match".
        guard let data = try? encoder.encode(snapshot) else { preconditionFailure("Link battle digest could not encode the battle") }
        return data
    }
}
