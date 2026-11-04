import PetDomain
import SwiftUI

struct HGSSPartyGrid<Slot: View>: View {
    let maximum: Int
    @ViewBuilder let slot: (Int) -> Slot
    var body: some View {
        HStack(alignment: .top, spacing: HGSS.Metrics.gap) {
            ForEach(0..<2, id: \.self) { column in
                VStack(spacing: HGSS.Metrics.partyRowGap) {
                    ForEach(Array(stride(from: column, to: maximum, by: 2)), id: \.self) { slot($0) }
                }
                .padding(.top, column == 1 ? HGSS.Metrics.partyStagger : 0)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct HGSSPartyCard<Sprite: View>: View {
    let pokemon: GamePokemon
    let isSelected: Bool
    let isActive: Bool
    @ViewBuilder let sprite: () -> Sprite
    var body: some View {
        HStack(spacing: 4) {
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    HGSSBallMark().offset(x: -4, y: -6)
                    sprite()
                    if pokemon.learning?.pending.isEmpty == false {
                        Text("!").font(HGSS.text()).foregroundStyle(.white).padding(.horizontal, 3)
                            .background(HGSS.selection).offset(x: 36, y: -4)
                    }
                }
                Text("Lv.\(pokemon.progression.profile.level)")
                    .font(HGSS.font(14, bold: true))
            }
            .frame(width: HGSS.ds(40))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 3) {
                    Text(PokemonDisplayName.name(for: pokemon.name)).font(HGSS.text()).lineLimit(1)
                    Spacer(minLength: 0)
                    if isActive { Text("대표").font(HGSS.font(11)).foregroundStyle(.yellow) }
                }
                HGSSHPBar(current: pokemon.hp, maximum: pokemon.maxHP)
                HStack {
                    if pokemon.hp == 0 || pokemon.status != nil {
                        Text(pokemon.hp == 0 ? "기절" : pokemon.status?.displayName ?? "")
                            .font(HGSS.font(12)).foregroundStyle(.yellow)
                    }
                    Spacer(minLength: 0)
                    Text("\(pokemon.hp) / \(pokemon.maxHP)").font(HGSS.font(18, bold: true))
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: HGSS.Metrics.partySlot)
        .foregroundStyle(.white)
        .background {
            HGSSFrame().fill(isSelected ? HGSS.selectedGreen : HGSS.green)
                .overlay(alignment: .top) { Rectangle().fill(HGSS.darkGreen).frame(height: 24).padding(4) }
        }
        .overlay { HGSSFrame().stroke(isSelected ? HGSS.selection : HGSS.darkGreen, lineWidth: isSelected ? 4 : 2) }
        .overlay { HGSSFrame().stroke(Color(red: 0.65, green: 0.91, blue: 0.58), lineWidth: 2).padding(4) }
    }
}
