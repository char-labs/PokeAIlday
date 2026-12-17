import PetDomain
import SwiftUI

/// Whether the menu has the Lounge or opens the shop, PC and communication itself (spec 2026-12-03-lounge-setting).
/// On unless turned off; kept only on this Mac.
enum LoungeSetting {
    static let storageKey = "loungeEnabled"

    static func isOn(in defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: storageKey) as? Bool ?? true }
}

/// The settings row that turns the Lounge on or off: the shared switch line, then what turning it off does.
struct LoungeSettingRow: View {
    @AppStorage(LoungeSetting.storageKey) private var isOn = true
    /// Whether the settings cursor (arrow keys) is on the switch.
    var focused = false
    /// Called with the value to set: the other one when pressed, or the side ←/→ point to.
    let onSelect: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HGSSSwitchRow(title: L10n.t("라운지"), isOn: isOn, isFocused: focused) { onSelect(!isOn) }
                .frame(maxWidth: HGSS.ds(120))
            Text(L10n.t("끄면 상점·PC·통신을 메뉴에서 바로 열어요.")).font(HGSS.font(14)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("라운지"))
    }
}
