import Foundation

/// HGSS nickname rules (`NamingScreen_CreateArgs(…, POKEMON_NAME_LENGTH = 10, …)`).
public enum PokemonNickname {
    public static let maximumLength = 10

    /// Trimmed and cut to 10 characters. Empty text or the species name in any language clears the nickname.
    public static func normalized(_ text: String, species: String) -> String? {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximumLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let speciesNames = Set(AppLanguage.allCases.map { PokemonDisplayName.name(for: species, language: $0) } + [species])
        return speciesNames.contains(trimmed) ? nil : trimmed
    }
}
