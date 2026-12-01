import PetDomain
import SwiftUI

/// HGSS party context menu (`party_context_menu.c`): a small window at the lower right of the party screen.
struct HGSSPartyContextMenu: View {
    enum Option: CaseIterable {
        case summary, lead, item, swap, nickname, quit
        /// The entries behind `item`.
        case give, take
        /// The ENTER context's entries (msg_0300 137/138).
        case enter, noEntry
        var title: String {
            switch self {
            case .enter: L10n.t("참가하기")
            case .noEntry: L10n.t("참가 취소")
            case .summary: L10n.t("능력 보기")
            case .lead: L10n.t("대표 펫으로")
            case .item: L10n.t("도구")
            case .give: L10n.t("지니게 하다")
            case .take: L10n.t("맡다")
            case .swap: L10n.t("순서 바꾸기")
            case .nickname: L10n.t("이름 바꾸기")
            case .quit: L10n.t("그만두기")
            }
        }
    }

    /// HGSS offers SWITCH only in the field party menu, never during a battle; the same holds for the lead.
    /// `canLead` is false for the current lead and for a fainted Pokémon, so the entry is left out.
    static func options(inBattle: Bool, isLocalOnly: Bool, canLead: Bool) -> [Option] {
        guard !inBattle else { return [.summary, .quit] }
        return [.summary] + (canLead ? [.lead] : []) + (isLocalOnly ? [.item] : []) + [.swap] + (isLocalOnly ? [.nickname] : []) + [.quit]
    }

    static let itemOptions: [Option] = [.give, .take, .quit]

    /// ENTER context (party_menu.c `sub_0207B23C`): ENTER or NO ENTRY, SUMMARY, QUIT (msg_0300 137/138, 129, 135).
    static func entryOptions(entered: Bool) -> [Option] { [entered ? .noEntry : .enter, .summary, .quit] }

    let options: [Option]
    let selectedIndex: Int
    let onSelect: (Option) -> Void

    @Environment(\.isEnabled) private var enabled

    var body: some View {
        if enabled {
            HGSSContextMenuWindow(titles: options.map(\.title), selectedIndex: selectedIndex,
                                  // Six rows at the normal height run past the party screen's 328 points.
                                  rowHeight: options.count > 5 ? HGSS.Metrics.buttonHeight : HGSS.Metrics.menuButtonHeight,
                                  accessibilityLabel: L10n.t("포켓몬 메뉴")) { onSelect(options[$0]) }
        }
    }
}

/// The party screen's list window. HGSS also lists a Pokémon's moves and QUIT in it for PP items
/// (`PartyMenu_SelectMoveForPpRestoreOrPpUp`, `party_menu_items.c`).
struct HGSSContextMenuWindow: View {
    let titles: [String]
    let selectedIndex: Int
    var isEnabled: (Int) -> Bool = { _ in true }
    /// Options shown as unavailable that can still be picked, to say why.
    var isDimmed: (Int) -> Bool = { _ in false }
    var width = HGSS.ds(88)
    var rowHeight = HGSS.Metrics.menuButtonHeight
    let accessibilityLabel: String
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(spacing: HGSS.Metrics.inset) {
            ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                Button { onSelect(index) } label: { Text(title).frame(maxWidth: .infinity) }
                    .buttonStyle(HGSSButtonStyle(selected: index == selectedIndex, minimumHeight: rowHeight,
                                                 dimmed: isDimmed(index)))
                    .disabled(!isEnabled(index))
                    .accessibilityAddTraits(index == selectedIndex ? .isSelected : [])
            }
        }
        .frame(width: width)
        .padding(HGSS.Metrics.gap)
        .background(.white, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame().stroke(Color(red: 0.91, green: 0.64, blue: 0.03), lineWidth: 4) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
    }
}
