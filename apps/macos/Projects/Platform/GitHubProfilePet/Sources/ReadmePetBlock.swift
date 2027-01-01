import Foundation
import PetDomain

/// The profile README's pet block (spec 2026-12-21-github-readme-pet-gif §3): the app only ever adds or removes these
/// lines; everything outside the markers stays byte for byte.
public enum ReadmePetBlock {
    public static let gifPath = "pokeailday-pet.gif"
    public static let branch = "pokeailday"

    /// Only rewrite the image target inside a single managed block, including older Markdown embeds.
    static func migrated(_ readme: String, login: String) -> String? {
        guard let from = readme.range(of: start), let to = readme.range(of: end),
              from.upperBound <= to.lowerBound,
              !readme[from.upperBound...].contains(start), !readme[to.upperBound...].contains(end) else { return nil }
        let range = from.upperBound..<to.lowerBound
        let url = "https://raw.githubusercontent.com/\(login)/\(login)/refs/heads/\(branch)/\(gifPath)"
        let block = String(readme[range])
        let updated = block.replacingOccurrences(of: "src=\"./\(gifPath)\"", with: "src=\"\(url)\"")
            .replacingOccurrences(of: "src='./\(gifPath)'", with: "src='\(url)'")
            .replacingOccurrences(of: "](./\(gifPath))", with: "](\(url))")
        return updated == block ? nil : readme.replacingCharacters(in: range, with: updated)
    }

    static let start = "<!-- pokeailday-pet:start -->"
    static let end = "<!-- pokeailday-pet:end -->"
    /// The line naming the Mac that publishes by itself, by a random ID; only the one connected last does.
    private static func ownerLine(_ owner: String) -> String { "<!-- pokeailday-pet:mac \(owner) -->" }
    private static let ownerPattern = "<!-- pokeailday-pet:mac [^ ]+ -->"
    /// A blank line between the block and the user's own text.
    private static let gap = "\n\n"

    /// The linked image alone, for pasting by hand after "GIF로 저장". HTML rather than Markdown so the user can move and
    /// resize it by editing `align` and `width`, which starts at the GIF's own.
    public static func image(language: AppLanguage, gif: Data) -> String {
        let alt = L10n.t("PokeAIlday에서 키우는 내 대표 펫", in: language)
        return """
        <div align="center">
        <a href="https://pokeailday.com/#github-pet">
          <img src="./\(gifPath)" alt="\(alt)" width="\(width(of: gif))" />
        </a>
        </div>
        """
    }

    /// A GIF's width: the little-endian 16 bits after its 6-byte signature.
    static func width(of gif: Data) -> Int {
        let bytes = [UInt8](gif.prefix(8))
        return bytes.count == 8 ? Int(bytes[6]) | Int(bytes[7]) << 8 : 640
    }

    public static func block(language: AppLanguage, owner: String, gif: Data) -> String {
        "\(start)\n\(ownerLine(owner))\n\(image(language: language, gif: gif))\n\(end)"
    }

    /// The README with the block at the top, owned by `owner`. A block it already has stays where the user moved it and
    /// only its owner line changes; nil when that is this Mac already.
    public static func inserting(into readme: String?, language: AppLanguage, owner: String, gif: Data) -> String? {
        guard let readme else { return block(language: language, owner: owner, gif: gif) + "\n" }
        guard let from = readme.range(of: start) else { return block(language: language, owner: owner, gif: gif) + gap + readme }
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
