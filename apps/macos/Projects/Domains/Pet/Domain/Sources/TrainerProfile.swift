import Foundation

/// The player's Trainer Card identity (HGSS intro: gender, then a name of up to 7 characters; ID No. is 0...65535).
public struct TrainerProfile: Codable, Equatable, Sendable {
    public enum Appearance: String, Codable, Sendable, CaseIterable { case male, female }

    public static let maximumNameLength = 7

    public internal(set) var name: String
    public internal(set) var appearance: Appearance
    /// Drawn once when the card is first made; renaming keeps it.
    public let id: Int

    /// The ID No. as the card prints it.
    public var idText: String { String(format: "%05d", id) }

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
                                    id: Int = Int.random(in: 0...65_535)) -> StorageRejection? {
        guard let name = TrainerProfile.normalizedName(text) else { return .invalid }
        trainer = TrainerProfile(name: name, appearance: appearance, id: trainer?.id ?? min(max(id, 0), 65_535))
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
