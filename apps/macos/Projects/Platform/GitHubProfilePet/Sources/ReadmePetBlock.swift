import Foundation
import PetDomain

/// The profile README's pet block (spec 2026-12-21-github-readme-pet-gif §3): the app only ever adds or removes these
/// lines; everything outside the markers stays byte for byte.
public enum ReadmePetBlock {
    public static let gifPath = "pokeailday-pet.gif"
    static let start = "<!-- pokeailday-pet:start -->"
    static let end = "<!-- pokeailday-pet:end -->"
    /// The line naming the Mac that publishes by itself, by a random ID; only the one connected last does.
    private static func ownerLine(_ owner: String) -> String { "<!-- pokeailday-pet:mac \(owner) -->" }
    private static let ownerPattern = "<!-- pokeailday-pet:mac [^ ]+ -->"
    /// A blank line between the block and the user's own text.
    private static let gap = "\n\n"

    /// The linked image alone, for pasting by hand after "GIF로 저장".
    public static func image(language: AppLanguage) -> String {
        let alt = L10n.t("PokeAIlday에서 키우는 내 대표 펫", in: language)
        return "[![\(alt)](./\(gifPath))](https://pokeailday.com/#github-pet)"
    }

    public static func block(language: AppLanguage, owner: String) -> String {
        "\(start)\n\(ownerLine(owner))\n\(image(language: language))\n\(end)"
    }

    /// The README with the block at the top, owned by `owner`. A block it already has stays where the user moved it and
    /// only its owner line changes; nil when that is this Mac already.
    public static func inserting(into readme: String?, language: AppLanguage, owner: String) -> String? {
        guard let readme else { return block(language: language, owner: owner) + "\n" }
        guard let from = readme.range(of: start) else { return block(language: language, owner: owner) + gap + readme }
        if let line = ownerRange(in: readme) {
            return readme[line] == ownerLine(owner) ? nil : readme.replacingCharacters(in: line, with: ownerLine(owner))
        }
        let newline = readme[from.upperBound...].first == "\r\n" ? "\r\n" : "\n"
        return readme.replacingCharacters(in: from.upperBound..<from.upperBound, with: newline + ownerLine(owner))
    }

    /// Whether the block names another Mac. A block without an owner line (an earlier version's) belongs to anyone.
    static func isOwnedByAnother(_ readme: String, than owner: String) -> Bool {
        ownerRange(in: readme).map { readme[$0] != ownerLine(owner) } ?? false
    }

    private static func ownerRange(in readme: String) -> Range<String.Index>? {
        guard let from = readme.range(of: start) else { return nil }
        let to = readme.range(of: end, range: from.upperBound..<readme.endIndex)?.lowerBound ?? readme.endIndex
        return readme.range(of: ownerPattern, options: .regularExpression, range: from.upperBound..<to)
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
