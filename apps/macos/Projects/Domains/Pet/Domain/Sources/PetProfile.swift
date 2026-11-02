import Foundation

public struct PetProfile: Codable, Equatable, Sendable {
    public let speciesName: String
    public let level: Int
    public let experience: Int

    public init(speciesName: String, level: Int, experience: Int) {
        self.speciesName = speciesName
        self.level = level
        self.experience = experience
    }

    public static let starter = PetProfile(
        speciesName: "Pikachu",
        level: 5,
        experience: 0
    )
}
