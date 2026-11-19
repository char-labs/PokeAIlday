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
    let onSwitch: (UUID) -> Void
    let onCancel: () -> Void
    let onExit: () -> Void

    var exitTitle: String { isGym ? L10n.t("포기") : L10n.t("도망") }

    var selectionPrompt: String {
        forced && pokemon.first(where: { $0.id == activeID })?.hp == 0
            ? L10n.t("기절한 포켓몬을 교대해 주세요") : L10n.t("교대할 포켓몬을 선택하세요")
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(selectionPrompt)
                .font(HGSS.font(18)).frame(height: 32)
            HGSSPartyGrid(maximum: 6) { index in
                if pokemon.indices.contains(index) {
                    let member = pokemon[index]
                    Button { onSwitch(member.id) } label: {
                        HGSSPartyCard(pokemon: member, isSelected: selectedIndex == index,
                            isActive: member.id == activeID, isLead: index == 0) {
                            Group {
                                if let image = menuIcon(member.name) { Image(nsImage: image).resizable().interpolation(.none).scaledToFit() }
                                else { Image(systemName: "questionmark.circle") }
                            }.frame(width: 64, height: 64)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || member.hp <= 0 || member.id == activeID)
                    .opacity(member.hp > 0 ? 1 : 0.5)
                } else {
                    HGSSPartyArtwork(name: "party-empty").frame(width: 256, height: 96)
                }
            }
            HStack {
                Text(forced ? L10n.t("강제 교대는 상대의 추가 공격을 받지 않습니다.") : L10n.t("교대하면 상대가 한 번 행동합니다."))
                    .font(HGSS.font(12))
                Spacer()
                if !forced { Button(L10n.t("취소"), action: onCancel).disabled(busy) }
                Button(exitTitle, action: onExit).disabled(busy)
            }.padding(.horizontal, 10).frame(height: 48)
        }
        .frame(width: 512, height: 384, alignment: .top)
        .background(HGSS.paper)
        .buttonStyle(HGSSButtonStyle())
    }
}
