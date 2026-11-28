import PetDomain
import SwiftUI

/// Which part of 통신 is open.
enum CommunicationMode: Equatable {
    case menu, trade, battle

    /// A trade or a battle in progress (or one the panel returns to) skips the chooser.
    static func resolved(_ mode: CommunicationMode, tradeInProgress: Bool, battleInProgress: Bool = false) -> CommunicationMode {
        guard mode == .menu else { return mode }
        return tradeInProgress ? .trade : battleInProgress ? .battle : mode
    }
}

/// 통신: choose 교환 or 대전 (spec 2026-11-28-local-network-battle, screen 1).
struct HGSSCommunicationMenu: View {
    let onTrade: () -> Void
    let onBattle: () -> Void
    let onBack: () -> Void
    @State private var cursor = 0

    private var rows: [(title: String, icon: String, action: () -> Void)] {
        [(L10n.t("교환"), PopoverDestination.trade.icon, onTrade), (L10n.t("대전"), PopoverDestination.battle.icon, onBattle)]
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                HGSSMenuHeading(title: L10n.t("통신"), icon: PopoverDestination.trade.icon)
                Spacer()
            }
            .padding(.horizontal, 6)
            VStack(spacing: HGSS.Metrics.inset) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    Button(action: row.action) {
                        HGSSMenuButtonLabel(title: row.title, icon: row.icon)
                            .pixelPanel(fill: cursor == index ? HGSS.darkGreen : HGSS.menuGreen, lineWidth: 1)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.white)
                    .onHover { if $0 { cursor = index } }
                }
            }
            .padding(EdgeInsets(top: HGSS.Metrics.inset, leading: 12, bottom: HGSS.Metrics.inset, trailing: 12))
            Spacer(minLength: 0)
            HGSSPromptBar(text: L10n.t("근처 트레이너와 교환하거나 대전해요."), buttonHeight: HGSS.Metrics.menuButtonHeight, onBack: onBack)
                .padding(4)
        }
        .padding(4)
        .frame(width: 512, height: 384, alignment: .topLeading)
        .environment(\.colorScheme, .light)
        .gameKeyboard(priority: 20) { key in
            switch key {
            case .up, .down: cursor = 1 - cursor
            case .confirm: rows[cursor].action()
            case .cancel, .back: onBack()
            default: return false
            }
            return true
        }
    }
}
