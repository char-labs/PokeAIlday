import Foundation

/// The player's Trainer Card identity (HGSS intro: gender, then a name of up to 7 characters).
/// The ID is a UUID so two trainers can be told apart without a server; the card prints six characters of it.
public struct TrainerProfile: Codable, Equatable, Sendable {
    public enum Appearance: String, Codable, Sendable, CaseIterable { case male, female }

    public static let maximumNameLength = 7

    public internal(set) var name: String
    public internal(set) var appearance: Appearance
    /// Drawn once when the card is first made; renaming keeps it.
    public let id: UUID

    /// Crockford base32 without I, L, O and U, so the printed ID is easy to read aloud and compare.
    private static let idAlphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /// The ID No. as the card prints it: the first 30 bits of the UUID as six characters.
    public var idText: String { Self.idText(for: id) }

    public static func idText(for id: UUID) -> String {
        let bytes = id.uuid
        let bits = UInt32(bytes.0) << 24 | UInt32(bytes.1) << 16 | UInt32(bytes.2) << 8 | UInt32(bytes.3)
        return String((0..<6).map { idAlphabet[Int(bits >> (27 - 5 * UInt32($0))) & 31] })
    }

    init(name: String, appearance: Appearance, id: UUID) {
        self.name = name
        self.appearance = appearance
        self.id = id
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        appearance = try values.decode(Appearance.self, forKey: .appearance)
        // Development saves from before the UUID stored a number here; they get a new ID instead of failing to load.
        id = (try? values.decode(UUID.self, forKey: .id)) ?? UUID()
    }

    /// Trimmed and cut to 7 characters; empty text is not a name.
    public static func normalizedName(_ text: String) -> String? {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximumNameLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension TrainerGame {
    /// Makes the Trainer Card or changes its name and appearance. The ID No. is kept once drawn.
    @discardableResult
    public mutating func setTrainer(name text: String, appearance: TrainerProfile.Appearance,
                                    id: UUID = UUID()) -> StorageRejection? {
        guard let name = TrainerProfile.normalizedName(text) else { return .invalid }
        trainer = TrainerProfile(name: name, appearance: appearance, id: trainer?.id ?? id)
        return nil
    }

    /// A local adventure from before the Trainer Card: it has Pokémon but no trainer yet. Not asked mid-battle.
    public var needsTrainerCard: Bool { !serverAuthority && trainer == nil && !pokemon.isEmpty && battle == nil }

    /// The card's Pokédex number: every species ever caught plus the ones owned now, so evolved Pokémon and saves
    /// from before `caughtSpecies` was recorded still count what the player has.
    public var registeredSpeciesCount: Int {
        let owned = pokemon + storage.boxes.flatMap(\.slots).compactMap { $0 }
        return Set(caughtSpecies + owned.compactMap { KantoSpecies.species(named: $0.name)?.dexNumber }).count
    }

    /// The day the eighth badge was earned (the card back's Hall of Fame slot).
    public var allBadgesEarnedAt: Date? {
        earnedGymBadges.count >= GymBadge.allCases.count ? earnedGymBadges.map(\.earnedAt).max() : nil
    }

    public var firstBadgeEarnedAt: Date? { earnedGymBadges.map(\.earnedAt).min() }
}
