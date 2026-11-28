import Foundation

/// Runtime text catalogue. Keys are the Korean originals; other languages translate them in
/// `localization-<code>.json`. Templates name their values (`{pokemon}`) and may attach a Korean
/// particle (`{pokemon|이/가}`), which other languages ignore.
public enum L10n {
    private final class Anchor {}
    private static let state = LanguageState()

    /// Task-scoped override so tests and previews can render a language without changing the app's choice.
    @TaskLocal public static var scopedLanguage: AppLanguage?

    /// The display language. Defaults to the source language until the app applies the user's choice.
    public static var language: AppLanguage {
        get { scopedLanguage ?? state.language }
        set { state.language = newValue }
    }

    public static func with<T>(_ language: AppLanguage, _ body: () throws -> T) rethrows -> T {
        try $scopedLanguage.withValue(language, operation: body)
    }

    public static func t(_ source: String, _ values: KeyValuePairs<String, String> = [:]) -> String {
        t(source, in: language, values)
    }

    /// For identical source text with different meanings: other languages look up `"<source>#<context>"`.
    public static func t(_ source: String, context: String, _ values: KeyValuePairs<String, String> = [:]) -> String {
        t(source, in: language, key: "\(source)#\(context)", values)
    }

    public static func t(_ source: String, in language: AppLanguage, context: String, _ values: KeyValuePairs<String, String> = [:]) -> String {
        t(source, in: language, key: "\(source)#\(context)", values)
    }

    public static func t(_ source: String, in language: AppLanguage, _ values: KeyValuePairs<String, String> = [:]) -> String {
        t(source, in: language, key: source, values)
    }

    /// `names` are trainer names the player typed: in Korean a name that does not end in Hangul or a digit takes
    /// both particle forms ("Gold이(가)"), since its reading is unknown (`LearningText.attachToName`).
    public static func t(_ source: String, names: Set<String>, _ values: KeyValuePairs<String, String>) -> String {
        t(source, in: language, key: source, values, names: names)
    }

    public static func t(_ source: String, in language: AppLanguage, names: Set<String>, _ values: KeyValuePairs<String, String>) -> String {
        t(source, in: language, key: source, values, names: names)
    }

    /// A key missing from `language` falls back to `AppLanguage.fallback`, then to the Korean source.
    private static func t(_ source: String, in language: AppLanguage, key: String, _ values: KeyValuePairs<String, String>,
                          names: Set<String> = []) -> String {
        let values = Dictionary(values.map { ($0, $1) }, uniquingKeysWith: { _, last in last })
        guard language != .source,
              let match = lookup(key, in: [language, AppLanguage.fallback], catalog: catalog(for:)) else {
            return render(source, language: .source, values: values, names: names)
        }
        return render(match.template, language: match.language, values: values, names: names)
    }

    static func lookup(_ key: String, in chain: [AppLanguage],
                       catalog: (AppLanguage) -> [String: String]) -> (template: String, language: AppLanguage)? {
        for language in chain where language != .source {
            if let template = catalog(language)[key] { return (template, language) }
        }
        return nil
    }

    /// Whether `language` has a translation for `source`; used by completeness tests.
    public static func hasTranslation(_ source: String, in language: AppLanguage) -> Bool {
        language == .source || catalog(for: language)[source] != nil
    }

    public static func catalog(for language: AppLanguage) -> [String: String] {
        state.catalog(for: language) {
            guard language != .source,
                  let url = Bundle(for: Anchor.self).url(forResource: "localization-\(language.rawValue)", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let catalog = try? JSONDecoder().decode([String: String].self, from: data)
            else { return [:] }
            return catalog
        }
    }

    /// Names in `{name}` or `{name|particle}` placeholders, in order of appearance.
    public static func placeholders(in template: String) -> [String] {
        tokens(in: template).map(\.name)
    }

    static func render(_ template: String, language: AppLanguage, values: [String: String], names: Set<String> = []) -> String {
        guard template.contains("{") else { return template }
        var result = ""
        var index = template.startIndex
        for token in tokens(in: template) {
            result += template[index..<token.range.lowerBound]
            if let value = values[token.name] {
                result += language != .korean ? value
                    : names.contains(token.name) ? LearningText.attachToName(token.particle, to: value)
                    : LearningText.attach(token.particle, to: value)
            } else {
                result += template[token.range]
            }
            index = token.range.upperBound
        }
        result += template[index...]
        // "the wild PIDGEY" opens a sentence as "The wild PIDGEY" (HGSS msg_0197).
        if language != .korean, template.hasPrefix("{"), let first = result.first, first.isLowercase {
            result = first.uppercased() + result.dropFirst()
        }
        return result
    }

    private struct Token { let range: Range<String.Index>; let name: String; let particle: String? }

    private static func tokens(in template: String) -> [Token] {
        var tokens: [Token] = []
        var searchStart = template.startIndex
        while let open = template[searchStart...].firstIndex(of: "{"),
              let close = template[open...].firstIndex(of: "}") {
            let body = template[template.index(after: open)..<close]
            let parts = body.split(separator: "|", maxSplits: 1).map(String.init)
            if let name = parts.first, !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber }) {
                tokens.append(Token(range: open..<template.index(after: close), name: name, particle: parts.count > 1 ? parts[1] : nil))
            }
            searchStart = template.index(after: close)
        }
        return tokens
    }
}

private final class LanguageState: @unchecked Sendable {
    private let lock = NSLock()
    private var current: AppLanguage = LanguageState.initial
    #if DEBUG
    /// Layout audits: `POKEAILDAY_RENDER_LANGUAGE=en` renders every screen in that language (see `make macos-audit-en`).
    private static let initial = ProcessInfo.processInfo.environment["POKEAILDAY_RENDER_LANGUAGE"].flatMap(AppLanguage.init(rawValue:)) ?? .source
    #else
    private static let initial = AppLanguage.source
    #endif
    private var catalogs: [AppLanguage: [String: String]] = [:]

    var language: AppLanguage {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    func catalog(for language: AppLanguage, load: () -> [String: String]) -> [String: String] {
        if let cached = lock.withLock({ catalogs[language] }) { return cached }
        let loaded = load()
        lock.withLock { catalogs[language] = loaded }
        return loaded
    }
}
