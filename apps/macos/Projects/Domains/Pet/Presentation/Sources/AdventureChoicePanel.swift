import PetDomain
import SwiftUI

/// A DS-sized menu shared by entry, acquisition and recoverable connection states.
struct AdventureChoicePanel: View {
    @Environment(\.hgssAssetBundle) private var assetBundle
    struct Action: Identifiable {
        let id: String
        let title: String
        var enabled = true
        let perform: () -> Void
    }
    let title: String
    let message: String
    var detail: String? = nil
    var pokemon: String? = nil
    var busy = false
    let actions: [Action]
    @State private var cursor = 0

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 16) {
                if let pokemon, let image = HGSSBattleSpriteStore.image(name: pokemon, back: false, bundle: assetBundle) {
                    Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                        .frame(width: 88, height: 88).accessibilityHidden(true)
                }
                Text(title).font(HGSS.text()).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(message).font(HGSS.text(.secondary)).lineSpacing(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let detail {
                Text(detail).font(HGSS.font(15)).lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                Button {
                    cursor = index
                    action.perform()
                } label: {
                    HStack {
                        Rectangle().fill(cursor == index ? HGSS.coral : Color.clear).frame(width: 4, height: 14)
                        Text(action.title)
                        Spacer()
                    }.frame(height: 27)
                }
                .font(HGSS.text(.secondary))
                .buttonStyle(HGSSButtonStyle(selected: cursor == index))
                .disabled((busy && action.id != "dismiss") || !action.enabled)
                .accessibilityValue(cursor == index ? L10n.t("선택됨") : "")
            }
            Text(busy ? L10n.t("확인하고 있어요…") : L10n.t("↑ ↓ 선택 · Enter 확인 · Esc 돌아가기"))
                .font(HGSS.font(14))
        }
        .padding(20)
        .frame(width: 512, height: 384)
        .foregroundStyle(HGSS.ink)
        .background(HGSS.paper, in: HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0).strokeBorder(HGSS.ink, lineWidth: 4) }
        .gameKeyboard(priority: 260) { key in
            if key == .cancel || key == .back {
                if let action = actions.last, action.id == "dismiss", action.enabled { action.perform() }
                return true
            }
            guard !busy else { return true }
            if key == .confirm {
                if actions.indices.contains(cursor), actions[cursor].enabled { actions[cursor].perform() }
                return true
            }
            if key == .up || key == .left { cursor = max(0, cursor - 1); return true }
            if key == .down || key == .right { cursor = min(actions.count - 1, cursor + 1); return true }
            // Do not leak number/menu shortcuts into the game behind an onboarding screen.
            return key != .help
        }
    }
}
