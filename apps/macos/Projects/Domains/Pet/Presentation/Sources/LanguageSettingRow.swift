import PetDomain
import SwiftUI

/// Language choice for the settings screens. Selecting applies immediately; `PetView` rebuilds the
/// panel when the stored preference changes.
struct LanguageSettingRow: View {
    @AppStorage(LanguagePreference.storageKey) private var stored = LanguagePreference.system.storedValue
    /// The option under the settings cursor (arrow keys), drawn like a selected HGSS button.
    var focused: LanguagePreference?

    private var selection: LanguagePreference { LanguagePreference(storedValue: stored) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.t("언어")).font(HGSS.font(18, bold: true))
            HStack(spacing: 8) {
                ForEach(LanguagePreference.all) { option in
                    Button { Self.select(option) } label: {
                        Text((option == selection ? "▶ " : "") + option.label)
                            .font(HGSS.font(14, bold: option == selection))
                    }
                    .buttonStyle(HGSSButtonStyle(selected: option == focused))
                    .accessibilityLabel(option.label)
                    .accessibilityAddTraits(option == selection ? .isSelected : [])
                }
            }
            if selection == .system {
                Text(L10n.t("현재 {language}", ["language": selection.resolved().nativeName]))
                    .font(HGSS.font(14)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("언어"))
    }

    static func select(_ option: LanguagePreference) {
        // Text lookups read L10n.language, so switch it before the stored value triggers the redraw.
        L10n.language = option.resolved()
        UserDefaults.standard.set(option.storedValue, forKey: LanguagePreference.storageKey)
    }
}
