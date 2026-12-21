import PetDomain

/// The profile README's pet block (spec 2026-12-21-github-readme-pet-gif §3): the app only ever adds or removes these
/// lines; everything outside the markers stays byte for byte.
public enum ReadmePetBlock {
    public static let gifPath = "pokeailday-pet.gif"
    static let start = "<!-- pokeailday-pet:start -->"
    static let end = "<!-- pokeailday-pet:end -->"
    /// A blank line between the block and the user's own text.
    private static let gap = "\n\n"

    /// The linked image alone, for pasting by hand after "GIF로 저장".
    public static func image(language: AppLanguage) -> String {
        let alt = L10n.t("PokeAIlday에서 키우는 내 대표 펫", in: language)
        return "[![\(alt)](./\(gifPath))](https://pokeailday.com/#github-pet)"
    }

    public static func block(language: AppLanguage) -> String {
        "\(start)\n\(image(language: language))\n\(end)"
    }

    /// The README with the block at the top, or nil when it already has one (wherever the user moved it).
    public static func inserting(into readme: String?, language: AppLanguage) -> String? {
        guard let readme else { return block(language: language) + "\n" }
        guard !readme.contains(start) else { return nil }
        return block(language: language) + gap + readme
    }

    /// The README without the block and the blank line after it, or nil when there is no block.
    public static func removing(from readme: String) -> String? {
        guard let from = readme.range(of: start), let to = readme.range(of: end, range: from.upperBound..<readme.endIndex)
        else { return nil }
        var upper = to.upperBound
        for _ in 0..<gap.count where upper < readme.endIndex && readme[upper] == "\n" {
            upper = readme.index(after: upper)
        }
        return String(readme[..<from.lowerBound] + readme[upper...])
    }
}
