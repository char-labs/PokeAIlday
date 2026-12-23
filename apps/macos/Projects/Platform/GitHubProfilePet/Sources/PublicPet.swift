import PetDomain

/// What the GitHub profile GIF shows of the first party slot (spec 2026-12-21-github-readme-pet-gif): a change here is
/// what makes the app publish again. EXP is not shown, so it is not part of it.
public struct PublicPet: Codable, Equatable, Sendable {
    public let appearanceName: String
    public let isShiny: Bool
    /// Some species' pictures differ between male and female.
    public let isFemale: Bool
    public let level: Int
    /// The nameplate's language (`AppLanguage.rawValue`).
    public let language: String

    /// How long the public state must stay the same before it is published, so a run of level-ups makes one commit.
    public static let quietPeriod: Duration = .seconds(60)

    public init(appearanceName: String, isShiny: Bool, isFemale: Bool, level: Int, language: String) {
        self.appearanceName = appearanceName
        self.isShiny = isShiny
        self.isFemale = isFemale
        self.level = level
        self.language = language
    }

    /// The first party slot, fainted or not; nil with an empty party.
    public init?(game: TrainerGame, language: AppLanguage) {
        guard let pet = game.pokemon.first else { return nil }
        self.init(pet: pet, language: language)
    }

    public init(pet: GamePokemon, language: AppLanguage) {
        self.init(appearanceName: pet.appearanceName, isShiny: pet.isShiny, isFemale: pet.gender == .female,
                  level: pet.progression.profile.level, language: language.rawValue)
    }
}
