import PetDomain

/// The local settings screen's controls in screen order; `PetView.settingsCursor` indexes `all`.
enum LocalSettingsRow: Equatable {
    case cloud, notifications
    case language(LanguagePreference)
    /// The Lounge switch.
    case lounge
    case nearby(NearbyOption)
    case update
    /// Erases the adventure and the app's settings after two confirmations (spec 2026-12-21-local-data-reset).
    case reset

    var language: LanguagePreference? {
        if case .language(let option) = self { return option }
        return nil
    }

    /// The settings line holding this control, the target the list scrolls to as the cursor moves.
    var line: String {
        switch self {
        case .cloud: "cloud"
        case .notifications: "notifications"
        case .language: "language"
        case .lounge: "lounge"
        case .nearby(let option): option.rawValue
        case .update: "update"
        case .reset: "reset"
        }
    }

    static var all: [LocalSettingsRow] { [.cloud, .notifications] + LanguagePreference.all.map(Self.language)
        + [.lounge] + NearbyOption.allCases.map(Self.nearby) + [.update, .reset] }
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
