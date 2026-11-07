import Foundation

/// One recipient's raw KO reward and the corresponding unchanged product XP scale.
public struct BattleExperienceAward: Equatable, Sendable {
    public let pokemonID: UUID
    public let rawExperience: Int
    public let initialNormalizedExperience: Int
    public let finalNormalizedExperience: Int
    public let initialLevel: Int
    public let finalLevel: Int

    public init(pokemonID: UUID, rawExperience: Int, initialNormalizedExperience: Int,
                finalNormalizedExperience: Int, initialLevel: Int, finalLevel: Int) {
        self.pokemonID = pokemonID; self.rawExperience = rawExperience
        self.initialNormalizedExperience = initialNormalizedExperience; self.finalNormalizedExperience = finalNormalizedExperience
        self.initialLevel = initialLevel; self.finalLevel = finalLevel
    }
}
