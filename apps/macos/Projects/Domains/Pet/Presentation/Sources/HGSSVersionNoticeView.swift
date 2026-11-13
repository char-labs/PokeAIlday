import SwiftUI
import PetDomain

/// One-time "what's new" panel shown after the app version increases.
struct HGSSVersionNoticeView: View {
    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    let version: String
    let lines: [String]
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("새로워진 점")).font(HGSS.font(24, bold: true)).accessibilityAddTraits(.isHeader)
            Text(L10n.t("PokeAIlday가 {version} 버전으로 새로워졌어요!", ["version": version])).font(HGSS.font(18))
            VStack(alignment: .leading, spacing: 8) {
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("▶").font(HGSS.font(12))
                        Text(line).font(HGSS.font(16)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            Button(L10n.t("확인"), action: onDismiss)
                .buttonStyle(HGSSButtonStyle(selected: true))
                .frame(maxWidth: .infinity)
        }
        .foregroundStyle(HGSS.ink)
        .padding(24).frame(width: 512, height: 384)
        .background(HGSS.paper)
        .overlay { HGSSFrame().stroke(HGSS.slate, lineWidth: 4).padding(6) }
        .gameKeyboard(priority: 200) { key in
            switch key {
            case .confirm, .cancel, .back: onDismiss()
            case .pocket: return false
            default: break
            }
            return true
        }
    }
}
