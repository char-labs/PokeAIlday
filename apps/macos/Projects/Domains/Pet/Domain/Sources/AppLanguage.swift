import Foundation

/// Languages the app ships. Adding one requires a case, `localization-<code>.json` and
/// `game-text-<code>.json`; completeness tests list anything missing.
public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Source language: UI text keys are the Korean originals.
    case korean = "ko"
    case english = "en"

    public static let source: AppLanguage = .korean
    /// Used when none of the system's preferred languages is supported.
    public static let fallback: AppLanguage = .english

    public var id: String { rawValue }

    /// Each language is listed in its own name.
    public var nativeName: String {
        switch self {
        case .korean: "한국어"
        case .english: "English"
        }
    }

    /// The first supported language in macOS's preferred-language order.
    public static func preferred(from languages: [String]) -> AppLanguage {
        for identifier in languages {
            let code = Locale(identifier: identifier).language.languageCode?.identifier
                ?? String(identifier.prefix(2))
            if let match = allCases.first(where: { $0.rawValue == code }) { return match }
        }
        return fallback
    }
}

/// The user's choice in Settings: follow the system or a fixed language.
public enum LanguagePreference: Equatable, Sendable, Identifiable {
    case system
    case fixed(AppLanguage)

    public static let storageKey = "app-language"
    public static let all: [LanguagePreference] = [.system] + AppLanguage.allCases.map { .fixed($0) }

    public init(storedValue: String?) {
        self = storedValue.flatMap(AppLanguage.init(rawValue:)).map(LanguagePreference.fixed) ?? .system
    }

    public static func stored(in defaults: UserDefaults = .standard) -> LanguagePreference {
        LanguagePreference(storedValue: defaults.string(forKey: storageKey))
    }

    public var storedValue: String {
        switch self {
        case .system: "system"
        case let .fixed(language): language.rawValue
        }
    }

    public var id: String { storedValue }

    public func resolved(systemLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        switch self {
        case .system: AppLanguage.preferred(from: systemLanguages)
        case let .fixed(language): language
        }
    }

    /// The settings label. A fixed language keeps its native name so it stays recognisable.
    public var label: String {
        switch self {
        case .system: L10n.t("시스템 언어")
        case let .fixed(language): language.nativeName
        }
    }
}
