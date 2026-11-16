import PetDomain
import SwiftUI

/// HGSS party context menu (`party_context_menu.c`): a small window at the lower right of the party screen.
struct HGSSPartyContextMenu: View {
    enum Option: CaseIterable {
        case summary, swap, nickname, quit
        var title: String {
            switch self {
            case .summary: L10n.t("능력 보기")
            case .swap: L10n.t("순서 바꾸기")
            case .nickname: L10n.t("닉네임")
            case .quit: L10n.t("그만두기")
            }
        }
    }

    let options: [Option]
    let selectedIndex: Int
    let onSelect: (Option) -> Void

    var body: some View {
        VStack(spacing: HGSS.Metrics.inset) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                Button { onSelect(option) } label: { Text(option.title).frame(maxWidth: .infinity) }
                    .buttonStyle(HGSSButtonStyle(selected: index == selectedIndex))
                    .accessibilityAddTraits(index == selectedIndex ? .isSelected : [])
            }
        }
        .frame(width: HGSS.ds(88))
        .padding(HGSS.Metrics.gap)
        .background(.white, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame().stroke(Color(red: 0.91, green: 0.64, blue: 0.03), lineWidth: 4) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("포켓몬 메뉴"))
    }
}
