import AppKit
import PetDomain
import SwiftUI

/// Uses the existing DS party artwork inside the lower battle screen, for Gym and wild battles.
struct HGSSGymPartyPicker: View {
    let pokemon: [GamePokemon]
    let activeID: UUID?
    let selectedIndex: Int
    let forced: Bool
    let busy: Bool
    let menuIcon: (String) -> NSImage?
    /// Gym battles end with a forfeit; wild battles end by trying to run, as in the battle menu.
    let isGym: Bool
    /// A wild Pokémon waiting to be fought: shifting only picks the lead, and the exit leaves it for later.
    var beforeBattle = false
    let onSwitch: (UUID) -> Void
    let onCancel: () -> Void
    let onExit: () -> Void

    var exitTitle: String { isGym ? L10n.t("포기") : L10n.t("도망") }

    /// Cursor slots after the party: CANCEL (not on a forced switch), then the exit.
    static func controlCount(forced: Bool) -> Int { forced ? 1 : 2 }
    private var cancelIndex: Int? { forced ? nil : pokemon.count }

    /// Cards move like the party screen; ↓ (or → on the last card) reaches the buttons, ←/→ walk them, ↑ returns.
    static func cursor(after key: GameKey, from index: Int, count: Int, forced: Bool) -> Int {
        let buttons = Array(count..<(count + controlCount(forced: forced)))
        if case .number = key { return GamePartyNavigation.move(key, index: min(index, count), count: count) }
        guard buttons.contains(index) else { return GamePartyNavigation.move(key, index: index, count: count) }
        switch key {
        case .up: return count - 1
        case .left, .right: return GameListNavigation.move(key, index: index, selectable: buttons)
        default: return index
        }
    }
    private var exitIndex: Int { pokemon.count + (forced ? 0 : 1) }

    /// battle_party line 6 ("Choose a Pokémon."), the same for every switch. Korean follows the Korean Platinum ROM.
    var selectionPrompt: String { L10n.t("포켓몬을 선택해 주십시오") }

    var body: some View {
        VStack(spacing: 0) {
            Text(selectionPrompt)
                .hgssDialogue(compact: true).frame(height: 32)
            HGSSPartyGrid(maximum: 6) { index in
                if pokemon.indices.contains(index) {
                    let member = pokemon[index]
                    Button { onSwitch(member.id) } label: {
                        HGSSPartyCard(pokemon: member, isSelected: selectedIndex == index,
                            isActive: member.id == activeID, isLead: index == 0) {
                            Group {
                                if let image = menuIcon(member.appearanceName) { Image(nsImage: image).resizable().interpolation(.none).scaledToFit() }
                                else { Image(systemName: "questionmark.circle") }
                            }.frame(width: 64, height: 64)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .opacity(member.hp > 0 ? 1 : 0.5)
                } else {
                    HGSSPartyArtwork(name: "party-empty").frame(width: 256, height: 96)
                }
            }
            HStack {
                Text(beforeBattle ? L10n.t("교체한 포켓몬이 먼저 나가요.") : forced ? L10n.t("강제 교대는 상대의 추가 공격을 받지 않습니다.") : L10n.t("교대하면 상대가 한 번 행동합니다."))
                    .font(HGSS.font(12))
                Spacer()
                if !forced {
                    Button(L10n.t("취소"), action: onCancel).disabled(busy)
                        .buttonStyle(HGSSButtonStyle(selected: selectedIndex == cancelIndex))
                }
                Button(exitTitle, action: onExit).disabled(busy)
                    .buttonStyle(HGSSButtonStyle(selected: selectedIndex == exitIndex))
            }.padding(.horizontal, 10).frame(height: 48)
        }
        .frame(width: 512, height: 384, alignment: .top)
        .background(HGSS.paper)
        .buttonStyle(HGSSButtonStyle())
        .gameKeyboard(priority: 20) { key in
            guard key == .cancel || key == .back else { return false }
            if !forced && !busy { onCancel() }
            return true
        }
    }
}
