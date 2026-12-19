import AppKit
import PetDomain
import SwiftUI

struct HGSSPartyGrid<Slot: View>: View {
    let maximum: Int
    /// Extends the party background below the last row, e.g. down to a prompt bar.
    var height: CGFloat? = nil
    @ViewBuilder let slot: (Int) -> Slot
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(0..<2, id: \.self) { column in
                VStack(spacing: 0) {
                    ForEach(Array(stride(from: column, to: maximum, by: 2)), id: \.self) { slot($0) }
                }
                .padding(.top, column == 1 ? HGSS.ds(8) : 0)
                .frame(width: HGSS.ds(128))
            }
        }
        .frame(height: height, alignment: .top)
        .background(alignment: .top) {
            HGSSPartyArtwork(name: "party-background").frame(width: HGSS.ds(256), height: HGSS.ds(192))
        }
        .clipped()
    }
}

struct HGSSPartyCard<Sprite: View>: View {
    let pokemon: GamePokemon
    let isSelected: Bool
    let isActive: Bool
    var isLead = false
    /// The slot chosen with SWITCH while the player picks where it goes.
    var isSwapSource = false
    /// TM/HM use: ABLE!/UNABLE!/LEARNED in the compatibility window instead of the HP bar and HP numbers
    /// (party_context_menu.c `PartyMenu_DrawPartyMonsList_UseTMHM`, window MON1_COMPAT at tile 6,4).
    var compatibility: String? = nil
    @ViewBuilder let sprite: () -> Sprite
    private var ratio: Double { min(1, max(0, Double(pokemon.hp) / Double(max(1, pokemon.maxHP)))) }
    var body: some View {
        ZStack(alignment: .topLeading) {
            HGSSPartyArtwork(name: "party-\(isLead ? "lead" : "member")\(compatibility == nil ? "" : "-compat")\(isSelected ? "-selected" : "")")
            HGSSPartyArtwork(name: "party-ball").frame(width: 64, height: 64).offset(x: 0, y: -4)
            HGSSPartyBouncingIcon(selected: isSelected, hp: pokemon.hp,
                maximumHP: pokemon.maxHP, hasStatus: pokemon.status != nil, icon: sprite)
                .offset(x: 32, y: 0)
            if pokemon.heldItem != nil {
                HGSSPartyArtwork(name: "party-held-item").frame(width: 16, height: 16).offset(x: 60, y: 48)
            }
            Text(PokemonDisplayName.name(of: pokemon)).font(HGSS.font(22))
                .hgssFit()
                .shadow(color: .black.opacity(0.65), radius: 0, x: 2, y: 2)
                .frame(width: 142, alignment: .leading).offset(x: 92, y: 20)
            Text(pokemon.gender == .female ? "♀" : pokemon.gender == .male ? "♂" : "")
                .font(HGSS.font(18))
                .foregroundStyle(pokemon.gender == .female ? Color.red : Color.blue)
                .offset(x: 234, y: 16).accessibilityLabel(pokemon.gender == .female ? L10n.t("암컷") : pokemon.gender == .male ? L10n.t("수컷") : L10n.t("성별 없음"))
            if compatibility == nil {
                HGSSFrame(radius: HGSS.Radius.bar, insetAmount: 0).fill(Color(red: 0.12, green: 0.20, blue: 0.15))
                    .frame(width: 100, height: 8).offset(x: 126, y: 52)
                Rectangle().fill(ratio <= 0.2 ? Color.red : ratio <= 0.5 ? Color.yellow : Color(red: 0, green: 0.95, blue: 0.12))
                    .frame(width: floor(50 * ratio) * 2, height: 8)
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.35)).frame(height: 2) }
                    .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.25)).frame(height: 2) }
                    .clipShape(HGSSFrame(radius: HGSS.Radius.bar, insetAmount: 0))
                    .offset(x: 126, y: 52)
            }
            if pokemon.hp <= 0 || pokemon.status != nil {
                HGSSStatusBadge(status: pokemon.status, fainted: pokemon.hp <= 0)
                    .offset(x: 10, y: 66)
            } else {
                HStack(spacing: 0) {
                    HGSSPartyArtwork(name: "party-number-level").frame(width: 32, height: 16)
                    HGSSPartyNumber(value: pokemon.progression.profile.level)
                }.offset(x: 10, y: 68)
            }
            if let compatibility {
                Text(compatibility).font(HGSS.font(22)).hgssFit()
                    .shadow(color: .black.opacity(0.65), radius: 0, x: 2, y: 2)
                    .frame(width: 160, alignment: .leading).offset(x: 92, y: 64)
            } else {
                HGSSPartyNumber(value: pokemon.hp)
                    .frame(width: 48, alignment: .trailing).offset(x: 112, y: 68)
                HGSSPartyArtwork(name: "party-number-slash").frame(width: 16, height: 16)
                    .offset(x: 168, y: 68)
                HGSSPartyNumber(value: pokemon.maxHP).offset(x: 184, y: 68)
            }
            if pokemon.learning?.pending.isEmpty == false {
                Text("!").font(HGSS.text()).foregroundStyle(.yellow).offset(x: 70, y: 4)
            }
        }
        .frame(width: HGSS.ds(128), height: HGSS.ds(48))
        .overlay {
            if isSwapSource {
                HGSSFrame(radius: HGSS.Radius.panel).fill(HGSS.medicineOrange.opacity(0.3)).padding(6)
                    .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.medicineOrange, lineWidth: 4).padding(6) }
                    .allowsHitTesting(false)
            }
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore)
        .contentShape(Rectangle())
        .accessibilityLabel(accessibilityText)
    }

    /// Joined in parts: one long `+` chain made the CI compiler give up type-checking.
    private var accessibilityText: String {
        let status: String = pokemon.hp <= 0 ? L10n.t("기절") : pokemon.status?.displayName ?? L10n.t("정상")
        let summary: String = L10n.t("{pokemon}, 레벨 {level}, HP {hp}/{maxHP}, {status}", [
            "pokemon": PokemonDisplayName.name(of: pokemon), "level": "\(pokemon.progression.profile.level)",
            "hp": "\(pokemon.hp)", "maxHP": "\(pokemon.maxHP)", "status": status,
        ])
        let parts: [String?] = [summary, isActive ? L10n.t(", 대표 포켓몬") : nil, isSwapSource ? L10n.t(", 이동할 포켓몬") : nil,
                                compatibility.map { ", \($0)" },
                                pokemon.heldItemDisplayName.map { L10n.t(", 지닌 도구 {item}", ["item": $0]) }]
        return parts.compactMap { $0 }.joined()
    }
}

/// An egg's slot: HGSS draws only the egg icon and "EGG" (`PartyMenu_DrawMonsList`, no level, HP or gender).
struct HGSSPartyEggCard: View {
    let isSelected: Bool
    @Environment(\.hgssAssetBundle) private var bundle

    var body: some View {
        ZStack(alignment: .topLeading) {
            HGSSPartyArtwork(name: "party-member-compat\(isSelected ? "-selected" : "")") // no HP bar for an egg
            HGSSPartyArtwork(name: "party-ball").frame(width: 64, height: 64).offset(x: 0, y: -4)
            if let sheet = HGSSEggArtwork.image("egg-icon", bundle: bundle),
               let cg = sheet.cgImage(forProposedRect: nil, context: nil, hints: nil),
               let icon = cg.cropping(to: CGRect(x: 0, y: 0, width: cg.width, height: cg.width)) {
                Image(decorative: icon, scale: 1).resizable().interpolation(.none)
                    .frame(width: 64, height: 64).offset(x: 32, y: 0)
            }
            Text(L10n.t("알")).font(HGSS.font(22)).hgssFit()
                .shadow(color: .black.opacity(0.65), radius: 0, x: 2, y: 2)
                .frame(width: 142, alignment: .leading).offset(x: 92, y: 20)
        }
        .frame(width: HGSS.ds(128), height: HGSS.ds(48))
        .foregroundStyle(.white)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("알"))
    }
}

struct HGSSPartyNumber: View {
    let value: Int
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(String(max(0, value)).enumerated()), id: \.offset) { _, digit in
                HGSSPartyArtwork(name: "party-number-\(digit)").frame(width: 16, height: 16)
            }
        }
        .accessibilityLabel(String(value))
    }
}

struct HGSSPartyArtwork: View {
    let name: String
    @Environment(\.hgssAssetBundle) private var bundle
    var body: some View {
        if let url = bundle.url(forResource: name, withExtension: "png"), let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().interpolation(.none)
        }
    }
}
