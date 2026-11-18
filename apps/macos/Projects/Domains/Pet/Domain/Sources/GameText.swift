import Foundation

/// Game names and descriptions for languages other than the Korean source data, read from
/// `game-text-<code>.json` (English: HGSS message banks, see scripts/import-hgss-english-text.py).
public enum GameText {
    public struct Entry: Decodable, Equatable, Sendable {
        public let name: String
        public let description: String
    }

    struct Table: Decodable, Sendable {
        let species: [String: String]
        let moves: [String: Entry]
        let abilities: [String: Entry]
        let natures: [String: String]
        let types: [String: String]
        let items: [String: Entry]
    }

    private final class Anchor {}
    private static let tables: [AppLanguage: Table] = Dictionary(uniqueKeysWithValues: AppLanguage.allCases.compactMap { language in
        guard let url = Bundle(for: Anchor.self).url(forResource: "game-text-\(language.rawValue)", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode(Table.self, from: data) else { return nil }
        return (language, table)
    })

    /// Whether `language` uses a translated table instead of the built-in Korean data.
    public static func isTranslated(_ language: AppLanguage = L10n.language) -> Bool {
        language != .source
    }

    public static func hasTable(for language: AppLanguage) -> Bool { tables[language] != nil }

    /// A translated language missing an entry falls back to `AppLanguage.fallback`; Korean callers keep their source data.
    private static func value<T>(_ field: KeyPath<Table, [String: T]>, _ key: String, _ language: AppLanguage) -> T? {
        guard language != .source else { return nil }
        return tables[language]?[keyPath: field][key] ?? tables[AppLanguage.fallback]?[keyPath: field][key]
    }

    public static func species(dexNumber: Int, language: AppLanguage = L10n.language) -> String? {
        value(\.species, String(dexNumber), language)
    }

    public static func move(id: Int, language: AppLanguage = L10n.language) -> Entry? {
        value(\.moves, String(id), language)
    }

    public static func ability(id: Int, language: AppLanguage = L10n.language) -> Entry? {
        value(\.abilities, String(id), language)
    }

    public static func nature(_ identifier: String, language: AppLanguage = L10n.language) -> String? {
        value(\.natures, identifier, language)
    }

    public static func type(_ identifier: String, language: AppLanguage = L10n.language) -> String? {
        value(\.types, identifier, language)
    }

    public static func item(_ identifier: String, language: AppLanguage = L10n.language) -> Entry? {
        if let item = value(\.items, identifier, language) { return item }
        guard let moveID = InventoryItem(rawValue: identifier)?.technicalMachineMoveID,
              let move = move(id: moveID, language: language) else { return nil }
        return Entry(name: "\(identifier.uppercased()) \(move.name)", description: move.description)
    }
}

/// Type labels shared by battle, summary and move screens.
public enum PokemonTypeName {
    private static let korean = [
        "normal": "노말", "fire": "불꽃", "water": "물", "grass": "풀", "electric": "전기", "ice": "얼음",
        "fighting": "격투", "poison": "독", "ground": "땅", "flying": "비행", "psychic": "에스퍼", "bug": "벌레",
        "rock": "바위", "ghost": "고스트", "dragon": "드래곤", "dark": "악", "steel": "강철",
    ]

    /// nil for an unknown type; callers keep their own placeholder.
    public static func name(for type: String) -> String? {
        let key = type.lowercased()
        return GameText.isTranslated() ? GameText.type(key) : korean[key]
    }
}
