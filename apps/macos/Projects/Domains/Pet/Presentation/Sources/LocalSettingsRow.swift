import PetDomain

/// The local settings screen's controls in screen order; `PetView.settingsCursor` indexes `all`.
enum LocalSettingsRow: Equatable {
    case notifications
    case language(LanguagePreference)
    case encounterTheme(EncounterWaitingTheme)
    /// The Lounge switch.
    case lounge
    case nearby(NearbyOption)
    case update

    var language: LanguagePreference? {
        if case .language(let option) = self { return option }
        return nil
    }

    var encounterTheme: EncounterWaitingTheme? {
        if case .encounterTheme(let theme) = self { return theme }
        return nil
    }

    /// The settings line holding this control, the target the list scrolls to as the cursor moves.
    var line: String {
        switch self {
        case .notifications: "notifications"
        case .language: "language"
        case .encounterTheme: "encounterTheme"
        case .lounge: "lounge"
        case .nearby(let option): option.rawValue
        case .update: "update"
        }
    }

    static var all: [LocalSettingsRow] { [.notifications] + LanguagePreference.all.map(Self.language)
        + EncounterWaitingTheme.allCases.map(Self.encounterTheme) + [.lounge] + NearbyOption.allCases.map(Self.nearby) + [.update] }
}

enum NearbyOption: String, CaseIterable {
    case visible, trades, battles

    var title: String {
        switch self {
        case .visible: L10n.t("근처 트레이너에게 내 카드 표시")
        case .trades: L10n.t("교환 신청 받기")
        case .battles: L10n.t("대전 신청 받기")
        }
    }

    @MainActor func value(_ preferences: NearbyPreferences) -> Bool {
        switch self {
        case .visible: preferences.visible
        case .trades: preferences.trades
        case .battles: preferences.battles
        }
    }

    @MainActor func set(_ preferences: NearbyPreferences, _ enabled: Bool) {
        switch self {
        case .visible: preferences.visible = enabled
        case .trades: preferences.trades = enabled
        case .battles: preferences.battles = enabled
        }
    }
}
