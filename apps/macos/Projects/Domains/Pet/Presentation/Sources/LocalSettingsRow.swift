import PetDomain

/// The local settings screen's controls in screen order; `PetView.settingsCursor` indexes `all`.
enum LocalSettingsRow: Equatable {
    case notifications
    case language(LanguagePreference)
    case encounterTheme(EncounterWaitingTheme)
    /// 켜기 (true) or 끄기 (false).
    case lounge(Bool)
    case update

    var language: LanguagePreference? {
        if case .language(let option) = self { return option }
        return nil
    }

    var encounterTheme: EncounterWaitingTheme? {
        if case .encounterTheme(let theme) = self { return theme }
        return nil
    }

    var lounge: Bool? {
        if case .lounge(let on) = self { return on }
        return nil
    }

    /// The settings line holding this control, the target the list scrolls to as the cursor moves.
    var line: String {
        switch self {
        case .notifications: "notifications"
        case .language: "language"
        case .encounterTheme: "encounterTheme"
        case .lounge: "lounge"
        case .update: "update"
        }
    }

    static var all: [LocalSettingsRow] { [.notifications] + LanguagePreference.all.map(Self.language)
        + EncounterWaitingTheme.allCases.map(Self.encounterTheme) + [.lounge(true), .lounge(false), .update] }
}
