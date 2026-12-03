import PetDomain
import SwiftUI

/// Whether the menu has the Lounge or opens the shop, PC and communication itself (spec 2026-12-03-lounge-setting).
/// On unless turned off; kept only on this Mac.
enum LoungeSetting {
    static let storageKey = "loungeEnabled"

    static func isOn(in defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: storageKey) as? Bool ?? true }
}

/// The settings row that turns the Lounge on or off, laid out like the language and waiting-screen rows.
struct LoungeSettingRow: View {
    @AppStorage(LoungeSetting.storageKey) private var isOn = true
    /// The option under the settings cursor (arrow keys): true for 켜기, false for 끄기.
    var focused: Bool?
    let onSelect: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.t("라운지")).font(HGSS.font(18, bold: true))
            HStack(spacing: 8) {
                ForEach([true, false], id: \.self) { option in
                    let label = option ? L10n.t("켜기") : L10n.t("끄기")
                    Button { onSelect(option) } label: {
                        Text((option == isOn ? "▶ " : "") + label).font(HGSS.font(14, bold: option == isOn))
                    }
                    .buttonStyle(HGSSButtonStyle(selected: option == focused))
                    .accessibilityLabel(label)
                    .accessibilityAddTraits(option == isOn ? .isSelected : [])
                }
            }
            Text(L10n.t("끄면 상점·PC·통신을 메뉴에서 바로 열어요.")).font(HGSS.font(14)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("라운지"))
    }
}
