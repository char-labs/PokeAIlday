import PetDomain
import SwiftUI

/// Which wild-encounter waiting screen the battle menu shows (spec 2026-12-03-encounter-waiting-theme).
/// Settings list 기존 first (2026-12-03 user request); 들판 stays the default.
public enum EncounterWaitingTheme: String, CaseIterable, Identifiable, Sendable {
    /// The 0.3.2 screens: the pet, the grass gauge and the YES/NO field window.
    case classic
    /// The one-screen meadow with the party and the "battle now?" question.
    case field

    public static let storageKey = "encounterWaitingTheme"
    public var id: String { rawValue }

    public init(storedValue: String) { self = Self(rawValue: storedValue) ?? .field }

    var label: String {
        switch self {
        case .field: L10n.t("들판")
        case .classic: L10n.t("기존")
        }
    }
}

/// The settings row that picks the waiting screen, laid out like the language row.
struct EncounterThemeSettingRow: View {
    @AppStorage(EncounterWaitingTheme.storageKey) private var stored = EncounterWaitingTheme.field.rawValue
    /// The option under the settings cursor (arrow keys), drawn like a selected HGSS button.
    var focused: EncounterWaitingTheme?
    let onSelect: (EncounterWaitingTheme) -> Void

    private var selection: EncounterWaitingTheme { EncounterWaitingTheme(storedValue: stored) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.t("배틀 대기 화면")).font(HGSS.font(18, bold: true))
            HStack(spacing: 8) {
                ForEach(EncounterWaitingTheme.allCases) { option in
                    Button { onSelect(option) } label: {
                        Text((option == selection ? "▶ " : "") + option.label)
                            .font(HGSS.font(14, bold: option == selection))
                    }
                    .buttonStyle(HGSSButtonStyle(selected: option == focused))
                    .accessibilityLabel(option.label)
                    .accessibilityAddTraits(option == selection ? .isSelected : [])
                }
            }
            Text(L10n.t("지금 {theme} 화면을 쓰고 있어요", ["theme": selection.label]))
                .font(HGSS.font(14)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("배틀 대기 화면"))
    }
}
